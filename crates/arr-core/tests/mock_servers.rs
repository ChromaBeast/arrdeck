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

#[tokio::test]
async fn releases_grab_and_episodes() {
    let s = sonarr().await;
    Mock::given(method("GET"))
        .and(path("/api/v3/release"))
        .and(query_param("episodeId", "77"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([
            {"guid": "g1", "indexerId": 3, "title": "Show.S01E01.1080p", "quality": {"quality": {"name": "WEB-DL 1080p"}},
             "size": 1_500_000_000u64, "protocol": "torrent", "seeders": 42, "ageHours": 5, "indexer": "Idx", "rejected": false, "rejections": []},
            {"guid": "g2", "indexerId": 4, "title": "Show.S01E01.720p", "quality": {"quality": {"name": "HDTV-720p"}},
             "size": 500, "protocol": "usenet", "age": 2, "indexer": "Nzb", "rejected": true, "rejections": ["Not an upgrade"]}
        ])))
        .mount(&s)
        .await;
    Mock::given(method("POST"))
        .and(path("/api/v3/release"))
        .and(body_string_contains("\"guid\":\"g1\""))
        .and(body_string_contains("\"indexerId\":3"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({})))
        .expect(1)
        .mount(&s)
        .await;
    Mock::given(method("GET"))
        .and(path("/api/v3/episode"))
        .and(query_param("seriesId", "1"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([
            {"id": 77, "seasonNumber": 1, "episodeNumber": 1, "title": "Pilot", "airDateUtc": "2022-02-18T08:00:00Z", "hasFile": true, "monitored": true}
        ])))
        .mount(&s)
        .await;

    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("sonarr", ServiceKind::Sonarr, &s.uri())])
        .unwrap();
    let rels = deck.releases("sonarr", 77).await.unwrap();
    assert_eq!(rels.len(), 2);
    assert_eq!(rels[0].quality, "WEB-DL 1080p");
    assert_eq!(rels[0].seeders, Some(42));
    assert_eq!(rels[1].age_hours, 48);
    assert!(rels[1].rejected && rels[1].rejections == ["Not an upgrade"]);
    assert_eq!(rels[1].protocol, Some(TransferProtocol::Usenet));
    deck.grab(&rels[0]).await.unwrap();

    let eps = deck.episodes("sonarr", 1).await.unwrap();
    assert_eq!(eps[0].title, "Pilot");
    assert!(eps[0].has_file && eps[0].air_date.is_some());
}

#[tokio::test]
async fn jellyfin_playback_and_remote_control() {
    let jf = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/Items"))
        .and(query_param("IncludeItemTypes", "Series"))
        .respond_with(ResponseTemplate::new(200).set_body_json(
            json!({"Items": [{"Id": "ser1", "Name": "Severance", "ProductionYear": 2022}]}),
        ))
        .mount(&jf)
        .await;
    Mock::given(method("GET"))
        .and(path("/Items"))
        .and(query_param("ParentId", "ser1"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"Items": [
            {"Id": "e1", "Name": "Hello", "ParentIndexNumber": 2, "IndexNumber": 1},
            {"Id": "e2", "Name": "Goodbye", "ParentIndexNumber": 2, "IndexNumber": 2, "RunTimeTicks": 36_000_000_000u64,
             "UserData": {"PlaybackPositionTicks": 6_000_000_000u64},
             "MediaStreams": [{"Index": 1, "Type": "Audio", "DisplayTitle": "English 5.1", "Language": "eng", "IsDefault": true},
                              {"Index": 2, "Type": "Subtitle", "DisplayTitle": "English", "Language": "eng"},
                              {"Index": 0, "Type": "Video"}]}
        ]})))
        .mount(&jf)
        .await;
    Mock::given(method("POST"))
        .and(path("/Sessions/s1/Playing/PlayPause"))
        .respond_with(ResponseTemplate::new(204))
        .expect(1)
        .mount(&jf)
        .await;
    Mock::given(method("POST"))
        .and(path("/Sessions/s1/Playing/Seek"))
        .and(query_param("seekPositionTicks", "900000000"))
        .respond_with(ResponseTemplate::new(204))
        .expect(1)
        .mount(&jf)
        .await;

    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("jf", ServiceKind::Jellyfin, &jf.uri())])
        .unwrap();
    let p = deck
        .playback("Severance", Some(2022), Some((2, 2)))
        .await
        .unwrap();
    assert_eq!(p.item_id, "e2");
    assert_eq!(p.resume_secs, 600);
    assert_eq!(p.runtime_secs, Some(3600));
    assert_eq!(p.subtitle.as_deref(), Some("S02E02 · Goodbye"));
    assert!(p
        .stream_url
        .ends_with("/Videos/e2/stream?static=true&api_key=key"));
    assert_eq!(p.tracks.len(), 2);
    assert!(deck
        .playback("Severance", None, Some((9, 9)))
        .await
        .is_err());

    deck.remote_control("jf", "s1", RemoteCommand::PlayPause)
        .await
        .unwrap();
    deck.remote_control("jf", "s1", RemoteCommand::Seek { position_secs: 90 })
        .await
        .unwrap();
}

#[tokio::test]
async fn test_connection_reports_a_summary() {
    let s = sonarr().await;
    Mock::given(method("GET"))
        .and(path("/api/v3/system/status"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"version": "4.0.11"})))
        .mount(&s)
        .await;
    let info = ArrDeck::test_connection(cfg("sonarr", ServiceKind::Sonarr, &s.uri()))
        .await
        .unwrap();
    assert_eq!(info.version, "4.0.11");
    assert_eq!(info.summary.as_deref(), Some("1 series"));
}
