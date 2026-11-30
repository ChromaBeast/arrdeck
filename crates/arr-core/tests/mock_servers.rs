//! End-to-end tests of ArrDeck against mocked Sonarr, qBittorrent, SABnzbd and Jellyfin servers.

use arr_core::*;
use serde_json::json;
use wiremock::matchers::{body_string_contains, header, method, path, query_param};
use wiremock::{Mock, MockServer, ResponseTemplate};

fn cfg(id: &str, kind: ServiceKind, url: &str) -> ServiceConfig {
    ServiceConfig {
        id: id.into(),
        kind,
        name: format!("{} test", kind.label()),
        base_url: url.into(),
        api_key: Some("key".into()),
        username: None,
        password: None,
    }
}

async fn sonarr() -> MockServer {
    let s = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/api/v3/series"))
        .and(header("X-Api-Key", "key"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([{
            "id": 1, "title": "Severance", "sortTitle": "severance", "year": 2022,
            "status": "continuing", "monitored": true, "network": "Apple TV+",
            "images": [{"coverType": "poster", "remoteUrl": "https://img/poster.jpg"}],
            "statistics": {"episodeFileCount": 15, "episodeCount": 19, "sizeOnDisk": 50_000_000_000u64}
        }])))
        .mount(&s)
        .await;
    Mock::given(method("GET"))
        .and(path("/api/v3/queue"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({
            "page": 1, "totalRecords": 1,
            "records": [{
                "id": 42, "title": "Severance.S02E03.1080p.WEB", "status": "downloading",
                "trackedDownloadStatus": "ok", "trackedDownloadState": "downloading",
                "size": 2000.0, "sizeleft": 500.0, "timeleft": "00:05:00",
                "downloadId": "ABC123", "protocol": "torrent", "downloadClient": "qBittorrent",
                "series": {"title": "Severance", "images": [{"coverType": "poster", "remoteUrl": "https://img/poster.jpg"}]},
                "episode": {"seasonNumber": 2, "episodeNumber": 3, "title": "Who Is Alive?"}
            }]
        })))
        .mount(&s)
        .await;
    s
}

async fn qbit() -> MockServer {
    let s = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/api/v2/torrents/info"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([
            {"hash": "abc123", "name": "Severance.S02E03.1080p.WEB", "state": "downloading",
             "progress": 0.75, "size": 2000, "amount_left": 500, "eta": 300, "dlspeed": 1_048_576, "category": "tv"},
            {"hash": "old999", "name": "Some.Linux.ISO", "state": "stalledUP",
             "progress": 1.0, "size": 10, "amount_left": 0, "eta": 8_640_000, "dlspeed": 0}
        ])))
        .mount(&s)
        .await;
    s
}

#[tokio::test]
async fn library_is_parsed_and_merged() {
    let s = sonarr().await;
    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("sonarr", ServiceKind::Sonarr, &s.uri())])
        .unwrap();

    let lib = deck.library(None).await;
    assert!(lib.errors.is_empty(), "{:?}", lib.errors);
    let item = &lib.items[0];
    assert_eq!(item.id, "sonarr:1");
    assert_eq!(item.title, "Severance");
    assert_eq!(item.have_count, 15);
    assert_eq!(item.total_count, 19);
    assert_eq!(item.poster_url.as_deref(), Some("https://img/poster.jpg"));
    assert!((item.completion - 15.0 / 19.0).abs() < 1e-9);

    // Asking only for movies skips Sonarr entirely.
    assert!(deck.library(Some(MediaKind::Movie)).await.items.is_empty());
}

#[tokio::test]
async fn queue_matches_torrents_to_sonarr_and_hides_untracked_seeds() {
    let (s, q) = (sonarr().await, qbit().await);
    let deck = ArrDeck::new();
    deck.set_services(vec![
        cfg("sonarr", ServiceKind::Sonarr, &s.uri()),
        cfg("qb", ServiceKind::Qbittorrent, &q.uri()),
    ])
    .unwrap();

    let queue = deck.queue(false).await;
    assert!(queue.errors.is_empty(), "{:?}", queue.errors);
    assert_eq!(queue.items.len(), 1, "seeding torrent should be hidden");
    let item = &queue.items[0];
    assert_eq!(item.title, "Severance");
    assert_eq!(item.subtitle.as_deref(), Some("S02E03 · Who Is Alive?"));
    assert_eq!(item.status, QueueStatus::Downloading);
    assert_eq!(item.speed_bps, Some(1_048_576));
    assert_eq!(item.arr_link.as_ref().map(|l| l.queue_id), Some(42));
    assert_eq!(
        item.downloader_link.as_ref().map(|l| l.native_id.as_str()),
        Some("abc123")
    );
    assert_eq!(queue.total_speed_bps, 1_048_576);

    assert_eq!(deck.queue(true).await.items.len(), 2);
}

#[tokio::test]
async fn one_broken_service_does_not_break_the_queue() {
    let q = qbit().await;
    let sab = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/api"))
        .respond_with(
            ResponseTemplate::new(200)
                .set_body_json(json!({"status": false, "error": "API Key Incorrect"})),
        )
        .mount(&sab)
        .await;

    let deck = ArrDeck::new();
    deck.set_services(vec![
        cfg("qb", ServiceKind::Qbittorrent, &q.uri()),
        cfg("sab", ServiceKind::Sabnzbd, &sab.uri()),
        cfg("dead", ServiceKind::Radarr, "http://127.0.0.1:9"),
    ])
    .unwrap();

    let queue = deck.queue(false).await;
    assert_eq!(queue.items.len(), 1);
    let failed: Vec<&str> = queue.errors.iter().map(|e| e.service_id.as_str()).collect();
    assert!(
        failed.contains(&"sab") && failed.contains(&"dead"),
        "{failed:?}"
    );
    assert!(queue
        .errors
        .iter()
        .any(|e| e.message.contains("rejected the credentials")));
}

#[tokio::test]
async fn qbittorrent_logs_in_and_falls_back_to_legacy_pause() {
    let q = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/api/v2/auth/login"))
        .and(body_string_contains("username=admin"))
        .respond_with(
            ResponseTemplate::new(200)
                .insert_header("set-cookie", "SID=s3cret; path=/")
                .set_body_string("Ok."),
        )
        .expect(1)
        .mount(&q)
        .await;
    // qBittorrent 4.x: /stop doesn't exist yet.
    Mock::given(method("POST"))
        .and(path("/api/v2/torrents/stop"))
        .respond_with(ResponseTemplate::new(404))
        .mount(&q)
        .await;
    Mock::given(method("POST"))
        .and(path("/api/v2/torrents/pause"))
        .and(header("cookie", "SID=s3cret"))
        .and(body_string_contains("hashes=abc"))
        .respond_with(ResponseTemplate::new(200))
        .expect(1)
        .mount(&q)
        .await;

    let mut c = cfg("qb", ServiceKind::Qbittorrent, &q.uri());
    c.username = Some("admin".into());
    c.password = Some("pw".into());
    let deck = ArrDeck::new();
    deck.set_services(vec![c]).unwrap();

    let item = QueueItem {
        id: "qb:abc".into(),
        service_id: "qb".into(),
        title: "x".into(),
        subtitle: None,
        release_name: None,
        media_kind: None,
        poster_url: None,
        status: QueueStatus::Downloading,
        progress: 0.0,
        size_bytes: 0,
        remaining_bytes: 0,
        eta_seconds: None,
        speed_bps: None,
        transfer_protocol: None,
        client_name: None,
        message: None,
        arr_link: None,
        downloader_link: Some(DownloaderLink {
            service_id: "qb".into(),
            native_id: "abc".into(),
        }),
    };
    deck.pause(&item).await.unwrap();
}

#[tokio::test]
async fn dashboard_combines_queue_calendar_and_jellyfin() {
    let s = sonarr().await;
    Mock::given(method("GET"))
        .and(path("/api/v3/calendar"))
        .and(query_param("includeSeries", "true"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([{
            "id": 9, "seriesId": 1, "seasonNumber": 2, "episodeNumber": 4, "title": "Woe's Hollow",
            "airDateUtc": "2099-01-01T02:00:00Z", "hasFile": false,
            "series": {"title": "Severance"}
        }])))
        .mount(&s)
        .await;
    let jf = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/Sessions"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([
            {"Id": "s1", "UserName": "sam", "DeviceName": "Apple TV", "Client": "Swiftfin",
             "NowPlayingItem": {"Id": "e1", "Type": "Episode", "Name": "Hello, Ms. Cobel", "SeriesName": "Severance",
                                "SeriesId": "ser1", "ParentIndexNumber": 2, "IndexNumber": 1, "RunTimeTicks": 36_000_000_000u64},
             "PlayState": {"PositionTicks": 6_000_000_000u64, "IsPaused": true}},
            {"Id": "idle", "UserName": "sam", "DeviceName": "Phone"}
        ])))
        .mount(&jf)
        .await;
    Mock::given(method("GET"))
        .and(path("/Items/Counts"))
        .respond_with(
            ResponseTemplate::new(200)
                .set_body_json(json!({"MovieCount": 10, "SeriesCount": 3, "EpisodeCount": 40})),
        )
        .mount(&jf)
        .await;

    let deck = ArrDeck::new();
    deck.set_services(vec![
        cfg("sonarr", ServiceKind::Sonarr, &s.uri()),
        cfg("jf", ServiceKind::Jellyfin, &jf.uri()),
    ])
    .unwrap();

    let d = deck.dashboard().await;
    // Date filtering for episodes is Sonarr's job (start/end query), so the core passes entries through.
    assert_eq!(d.upcoming.len(), 1);
    assert_eq!(d.upcoming[0].subtitle, "S02E04 · Woe's Hollow");
    assert_eq!(d.active_downloads, 1);
    assert_eq!(d.now_playing.len(), 1);
    let np = &d.now_playing[0];
    assert_eq!(np.title, "Severance");
    assert_eq!(np.position_secs, 600);
    assert_eq!(np.runtime_secs, Some(3600));
    assert!(np.paused);
    assert!(np
        .image_url
        .as_deref()
        .unwrap()
        .contains("/Items/ser1/Images/Primary"));
    assert_eq!(d.stats.as_ref().map(|s| s.movies), Some(10));
}

#[test]
fn rejects_duplicate_ids_and_missing_keys() {
    let deck = ArrDeck::new();
    let a = cfg("x", ServiceKind::Sonarr, "http://localhost:8989");
    assert!(deck.set_services(vec![a.clone(), a.clone()]).is_err());

    let mut no_key = a.clone();
    no_key.api_key = None;
    assert!(matches!(
        deck.set_services(vec![no_key]),
        Err(ArrError::Config { .. })
    ));

    let mut bad_url = a;
    bad_url.base_url = "ftp://nas".into();
    assert!(deck.set_services(vec![bad_url]).is_err());
    assert!(deck.services().is_empty());
}
