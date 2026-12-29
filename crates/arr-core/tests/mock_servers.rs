//! End-to-end tests of ArrDeck against mocked Sonarr, qBittorrent, SABnzbd and Jellyfin servers.

use arr_core::*;
use serde_json::{json, Value};
use wiremock::matchers::{body_string_contains, header, method, path, query_param};
use wiremock::{Mock, MockServer, ResponseTemplate};

fn cfg(id: &str, kind: ServiceKind, url: &str) -> ServiceConfig {
    ServiceConfig {
        id: id.into(),
        kind,
        name: format!("{} test", kind.label()),
        base_url: url.into(),
        remote_url: None,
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
                "seriesId": 1, "outputPath": "/downloads/Severance.S02E03.1080p.WEB",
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
async fn service_errors_do_not_echo_response_bodies() {
    let server = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/api/v3/system/status"))
        .respond_with(ResponseTemplate::new(502).set_body_string("token=fixture-secret"))
        .mount(&server)
        .await;

    let error = ArrDeck::test_connection(cfg("sonarr", ServiceKind::Sonarr, &server.uri()))
        .await
        .unwrap_err()
        .to_string();
    assert!(error.contains("HTTP 502"));
    assert!(!error.contains("fixture-secret"));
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
    assert_eq!(item.arr_link.as_ref().and_then(|l| l.media_id), Some(1));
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
        added_at: None,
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

/// A Jellyfin server whose token is an API key: `/Users/Me` fails, so ArrDeck picks the admin.
async fn jellyfin() -> MockServer {
    let jf = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/Users/Me"))
        .respond_with(ResponseTemplate::new(400))
        .mount(&jf)
        .await;
    Mock::given(method("GET"))
        .and(path("/Users"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([
            {"Id": "kid", "Name": "kid", "Policy": {"IsAdministrator": false}},
            {"Id": "u1", "Name": "sam", "Policy": {"IsAdministrator": true}}
        ])))
        .mount(&jf)
        .await;
    jf
}

#[tokio::test]
async fn jellyfin_playback_and_remote_control() {
    let jf = jellyfin().await;
    Mock::given(method("GET"))
        .and(path("/Items"))
        .and(query_param("IncludeItemTypes", "Series"))
        .and(query_param("userId", "u1"))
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
            {"Id": "e2", "Name": "Goodbye", "ParentIndexNumber": 2, "IndexNumber": 2}
        ]})))
        .mount(&jf)
        .await;
    Mock::given(method("GET"))
        .and(path("/Items/e2"))
        .and(query_param("userId", "u1"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({
            "Id": "e2", "Type": "Episode", "Name": "Goodbye", "SeriesName": "Severance", "SeriesId": "ser1",
            "ParentIndexNumber": 2, "IndexNumber": 2, "RunTimeTicks": 36_000_000_000u64,
            "UserData": {"PlaybackPositionTicks": 6_000_000_000u64},
            "Chapters": [{"Name": "Start", "StartPositionTicks": 0}, {"Name": "Act 2", "StartPositionTicks": 12_000_000_000u64}],
            "Trickplay": {"ms1": {"320": {"Width": 320, "Height": 180, "TileWidth": 10, "TileHeight": 10, "ThumbnailCount": 360, "Interval": 10000}}}
        })))
        .mount(&jf)
        .await;
    let streams = json!([
        {"Index": 0, "Type": "Video", "Codec": "hevc", "Width": 1920, "Height": 1080},
        {"Index": 1, "Type": "Audio", "DisplayTitle": "English 5.1", "Language": "eng", "IsDefault": true},
        {"Index": 2, "Type": "Audio", "DisplayTitle": "Commentary"},
        {"Index": 3, "Type": "Subtitle", "Codec": "pgssub", "DisplayTitle": "English PGS", "IsTextSubtitleStream": false},
        {"Index": 4, "Type": "Subtitle", "Codec": "srt", "DisplayTitle": "English SDH", "IsTextSubtitleStream": true, "IsExternal": true}
    ]);
    // Original quality: direct play.
    Mock::given(method("POST"))
        .and(path("/Items/e2/PlaybackInfo"))
        .and(body_string_contains("\"MaxStreamingBitrate\":400000000"))
        .and(body_string_contains("\"SubtitleStreamIndex\":-1"))
        .and(body_string_contains("\"UserId\":\"u1\""))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({
            "PlaySessionId": "ps1",
            "MediaSources": [{"Id": "ms1", "SupportsDirectPlay": true, "SupportsDirectStream": true,
                              "Bitrate": 12_000_000, "DefaultAudioStreamIndex": 1, "MediaStreams": streams}]
        })))
        .mount(&jf)
        .await;
    // 4 Mbps with the PGS track burned in: a transcode.
    Mock::given(method("POST"))
        .and(path("/Items/e2/PlaybackInfo"))
        .and(body_string_contains("\"MaxStreamingBitrate\":4000000"))
        .and(body_string_contains("\"SubtitleStreamIndex\":3"))
        .and(body_string_contains("\"AudioStreamIndex\":2"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({
            "PlaySessionId": "ps2",
            "MediaSources": [{"Id": "ms1", "SupportsDirectPlay": false, "SupportsDirectStream": false,
                              "TranscodingUrl": "/videos/e2/master.m3u8?MediaSourceId=ms1&SubtitleMethod=Encode",
                              "MediaStreams": streams}]
        })))
        .mount(&jf)
        .await;
    Mock::given(method("GET"))
        .and(path("/MediaSegments/e2"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"Items": [
            {"Type": "Outro", "StartTicks": 34_000_000_000u64, "EndTicks": 36_000_000_000u64},
            {"Type": "Intro", "StartTicks": 300_000_000, "EndTicks": 900_000_000}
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
    Mock::given(method("POST"))
        .and(path("/Sessions/s1/Playing/NextTrack"))
        .respond_with(ResponseTemplate::new(204))
        .expect(1)
        .mount(&jf)
        .await;
    Mock::given(method("POST"))
        .and(path("/Sessions/s1/Command"))
        .and(body_string_contains("\"Name\":\"SetVolume\""))
        .and(body_string_contains("\"Volume\":\"40\""))
        .respond_with(ResponseTemplate::new(204))
        .expect(1)
        .mount(&jf)
        .await;
    Mock::given(method("POST"))
        .and(path("/Sessions/s1/Command"))
        .and(body_string_contains("\"Name\":\"SetSubtitleStreamIndex\""))
        .and(body_string_contains("\"Index\":\"-1\""))
        .respond_with(ResponseTemplate::new(204))
        .expect(1)
        .mount(&jf)
        .await;
    Mock::given(method("POST"))
        .and(path("/Sessions/s1/Command/ToggleMute"))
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
    assert_eq!(p.title, "Severance");
    assert_eq!(p.resume_secs, 600);
    assert_eq!(p.runtime_secs, Some(3600));
    assert_eq!(p.subtitle.as_deref(), Some("S02E02 · Goodbye"));
    assert_eq!(p.play_method, PlayMethod::DirectPlay);
    assert_eq!(p.series_id.as_deref(), Some("ser1"));
    assert_eq!(p.play_session_id.as_deref(), Some("ps1"));
    assert_eq!(p.audio_index, Some(1));
    assert_eq!(p.video_label.as_deref(), Some("1080p HEVC"));
    assert!(p.stream_url.ends_with(
        "/Videos/e2/stream?static=true&MediaSourceId=ms1&PlaySessionId=ps1&api_key=key"
    ));
    assert_eq!(p.tracks.len(), 4);
    // The external SRT is loaded by URL; the embedded PGS plays inside the file.
    assert!(p.tracks[3]
        .url
        .as_deref()
        .unwrap()
        .contains("/Videos/e2/ms1/Subtitles/4/0/Stream.srt"));
    assert_eq!(p.tracks[2].position, Some(0));
    assert_eq!(p.chapters.len(), 2);
    assert_eq!(p.chapters[1].start_secs, 1200.0);
    assert_eq!(p.segments[0].kind, SegmentKind::Intro);
    assert_eq!(p.segments[0].end_secs, 90.0);
    assert_eq!(p.trickplay.as_ref().map(|t| t.thumbnail_count), Some(360));

    let t = deck
        .play_item(
            "jf",
            "e2",
            &PlaybackOptions {
                max_bitrate: Some(4_000_000),
                audio_index: Some(2),
                burn_subtitle: Some(3),
                media_source_id: Some("ms1".into()),
            },
        )
        .await
        .unwrap();
    assert_eq!(t.play_method, PlayMethod::Transcode);
    assert_eq!(t.burned_subtitle, Some(3));
    assert_eq!(t.audio_index, Some(2));
    assert!(t
        .stream_url
        .ends_with("/videos/e2/master.m3u8?MediaSourceId=ms1&SubtitleMethod=Encode&api_key=key"));

    assert!(deck
        .playback("Severance", None, Some((9, 9)))
        .await
        .is_err());

    for c in [
        RemoteCommand::PlayPause,
        RemoteCommand::Seek { position_secs: 90 },
        RemoteCommand::Next,
        RemoteCommand::SetVolume { level: 40 },
        RemoteCommand::SetSubtitle { index: -1 },
        RemoteCommand::ToggleMute,
    ] {
        deck.remote_control("jf", "s1", c).await.unwrap();
    }
}

#[tokio::test]
async fn jellyfin_reports_progress_and_writes_resume_for_api_keys() {
    let jf = jellyfin().await;
    for p in [
        "/Sessions/Playing",
        "/Sessions/Playing/Progress",
        "/Sessions/Playing/Stopped",
    ] {
        Mock::given(method("POST"))
            .and(path(p))
            .and(body_string_contains("\"PlaySessionId\":\"ps1\""))
            .respond_with(ResponseTemplate::new(204))
            .expect(1)
            .mount(&jf)
            .await;
    }
    Mock::given(method("POST"))
        .and(path("/UserItems/e2/UserData"))
        .and(query_param("userId", "u1"))
        .and(body_string_contains(
            "\"PlaybackPositionTicks\":12000000000",
        ))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({})))
        .expect(1)
        .mount(&jf)
        .await;
    Mock::given(method("POST"))
        .and(path("/UserItems/e2/UserData"))
        .and(body_string_contains("\"Played\":true"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({})))
        .expect(1)
        .mount(&jf)
        .await;

    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("jf", ServiceKind::Jellyfin, &jf.uri())])
        .unwrap();
    let report = |event, position_secs| PlaybackReport {
        event,
        service_id: "jf".into(),
        item_id: "e2".into(),
        media_source_id: Some("ms1".into()),
        play_session_id: Some("ps1".into()),
        play_method: PlayMethod::DirectPlay,
        position_secs,
        runtime_secs: Some(3600),
        paused: false,
        audio_index: Some(1),
        subtitle_index: None,
    };
    deck.report_playback(&report(ReportEvent::Start, 0.0))
        .await
        .unwrap();
    deck.report_playback(&report(ReportEvent::Progress, 1200.0))
        .await
        .unwrap();
    deck.report_playback(&report(ReportEvent::Stopped, 3500.0))
        .await
        .unwrap();
}

#[tokio::test]
async fn jellyfin_user_token_lists_continue_watching_and_toggles_state() {
    let jf = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/Users/Me"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"Id": "me", "Name": "sam"})))
        .mount(&jf)
        .await;
    Mock::given(method("GET"))
        .and(path("/UserItems/Resume"))
        .and(query_param("userId", "me"))
        .and(query_param("mediaTypes", "Video"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"Items": [
            {"Id": "e4", "Type": "Episode", "Name": "The Fog Bell", "SeriesName": "Harbor Lights", "SeriesId": "hl",
             "ParentIndexNumber": 1, "IndexNumber": 4, "RunTimeTicks": 28_800_000_000u64, "ImageTags": {"Primary": "t"},
             "UserData": {"PlaybackPositionTicks": 13_900_000_000u64, "Played": false}},
            {"Id": "m1", "Type": "Movie", "Name": "Quiet Orbit", "ProductionYear": 2021, "BackdropImageTags": ["b"],
             "UserData": {"PlaybackPositionTicks": 600_000_000u64, "IsFavorite": true}}
        ]})))
        .mount(&jf)
        .await;
    Mock::given(method("GET"))
        .and(path("/Shows/NextUp"))
        .and(query_param("enableResumable", "false"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"Items": [
            {"Id": "e5", "Type": "Episode", "Name": "Breakwater", "SeriesName": "Harbor Lights", "SeriesId": "hl",
             "ParentIndexNumber": 1, "IndexNumber": 5},
            {"Id": "x2", "Type": "Episode", "Name": "Tide", "SeriesName": "Saltmarsh", "SeriesId": "sm",
             "ParentIndexNumber": 2, "IndexNumber": 4, "ParentThumbItemId": "sm"}
        ]})))
        .mount(&jf)
        .await;
    Mock::given(method("GET"))
        .and(path("/Shows/hl/Episodes"))
        .and(query_param("startItemId", "e4"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"Items": [
            {"Id": "e4", "Type": "Episode", "Name": "The Fog Bell", "SeriesId": "hl", "ParentIndexNumber": 1, "IndexNumber": 4},
            {"Id": "e5", "Type": "Episode", "Name": "Breakwater", "SeriesName": "Harbor Lights", "SeriesId": "hl", "ParentIndexNumber": 1, "IndexNumber": 5}
        ]})))
        .mount(&jf)
        .await;
    Mock::given(method("GET"))
        .and(path("/Items"))
        .and(query_param("IncludeItemTypes", "Movie"))
        .and(query_param("userId", "me"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"Items": [
            {"Id": "m1", "Type": "Movie", "Name": "Quiet Orbit", "ProductionYear": 2021,
             "UserData": {"Played": true, "IsFavorite": false}}
        ]})))
        .mount(&jf)
        .await;
    Mock::given(method("DELETE"))
        .and(path("/UserPlayedItems/m1"))
        .and(query_param("userId", "me"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({})))
        .expect(1)
        .mount(&jf)
        .await;
    Mock::given(method("POST"))
        .and(path("/UserFavoriteItems/m1"))
        .and(query_param("userId", "me"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({})))
        .expect(1)
        .mount(&jf)
        .await;
    // A user token's session reports carry the resume point; no extra user-data write.
    Mock::given(method("POST"))
        .and(path("/Sessions/Playing/Stopped"))
        .respond_with(ResponseTemplate::new(204))
        .expect(1)
        .mount(&jf)
        .await;
    Mock::given(method("POST"))
        .and(path("/UserItems/m1/UserData"))
        .respond_with(ResponseTemplate::new(200))
        .expect(0)
        .mount(&jf)
        .await;

    json_get(&jf, "/Items", json!({"Items": []})).await;
    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("jf", ServiceKind::Jellyfin, &jf.uri())])
        .unwrap();
    let cw = deck.continue_watching().await;
    assert!(cw.errors.is_empty(), "{:?}", cw.errors);
    assert_eq!(cw.resume.len(), 2);
    let ep = &cw.resume[0];
    assert_eq!(ep.title, "Harbor Lights");
    assert_eq!(ep.subtitle.as_deref(), Some("S01E04 · The Fog Bell"));
    assert_eq!((ep.position_secs, ep.runtime_secs), (1390, Some(2880)));
    assert!(ep
        .image_url
        .as_deref()
        .unwrap()
        .contains("/Items/e4/Images/Primary"));
    assert!(ep
        .poster_url
        .as_deref()
        .unwrap()
        .contains("/Items/hl/Images/Primary"));
    assert!(cw.resume[1].favorite);
    assert!(cw.resume[1]
        .image_url
        .as_deref()
        .unwrap()
        .contains("/Items/m1/Images/Backdrop"));
    // Harbor Lights is already in the resume row.
    assert_eq!(cw.next_up.len(), 1);
    assert_eq!(cw.next_up[0].item_id, "x2");
    assert!(cw.next_up[0]
        .image_url
        .as_deref()
        .unwrap()
        .contains("/Items/sm/Images/Thumb"));

    let next = deck.next_episode("jf", "hl", "e4").await.unwrap().unwrap();
    assert_eq!((next.item_id.as_str(), next.number), ("e5", Some(5)));

    let movie = deck
        .jellyfin_title("Quiet Orbit", Some(2021), false)
        .await
        .unwrap()
        .unwrap();
    assert!(movie.played && !movie.favorite);
    deck.set_played("jf", "m1", false).await.unwrap();
    deck.set_favorite("jf", "m1", true).await.unwrap();
    deck.report_playback(&PlaybackReport {
        event: ReportEvent::Stopped,
        service_id: "jf".into(),
        item_id: "m1".into(),
        media_source_id: None,
        play_session_id: None,
        play_method: PlayMethod::Transcode,
        position_secs: 3000.0,
        runtime_secs: Some(6000),
        paused: true,
        audio_index: None,
        subtitle_index: None,
    })
    .await
    .unwrap();
}

#[tokio::test]
async fn jellyfin_sessions_expose_remote_state() {
    let jf = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/Sessions"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([
            {"Id": "s1", "UserName": "sam", "DeviceName": "TV", "Client": "Jellyfin Web",
             "Capabilities": {"SupportedCommands": ["SetVolume", "SetAudioStreamIndex"]},
             "NowPlayingItem": {"Id": "m1", "Type": "Movie", "Name": "Quiet Orbit", "RunTimeTicks": 60_000_000_000u64},
             "PlayState": {"PositionTicks": 10_000_000, "VolumeLevel": 65, "IsMuted": true,
                           "AudioStreamIndex": 2, "SubtitleStreamIndex": -1, "PlayMethod": "Transcode"}}
        ])))
        .mount(&jf)
        .await;
    Mock::given(method("GET"))
        .and(path("/Items/Counts"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({})))
        .mount(&jf)
        .await;
    Mock::given(method("GET"))
        .and(path("/Items/m1"))
        .respond_with(
            ResponseTemplate::new(200).set_body_json(json!({"MediaStreams": [
                {"Index": 1, "Type": "Audio", "DisplayTitle": "English"},
                {"Index": 2, "Type": "Audio", "DisplayTitle": "Commentary"},
                {"Index": 3, "Type": "Subtitle", "Codec": "srt", "DisplayTitle": "English"}
            ]})),
        )
        .mount(&jf)
        .await;
    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("jf", ServiceKind::Jellyfin, &jf.uri())])
        .unwrap();
    let d = deck.dashboard().await;
    let n = &d.now_playing[0];
    assert_eq!(n.item_id.as_deref(), Some("m1"));
    assert_eq!((n.volume, n.muted), (Some(65), true));
    assert_eq!((n.audio_index, n.subtitle_index), (Some(2), Some(-1)));
    assert_eq!(n.play_method.as_deref(), Some("Transcode"));
    assert_eq!(
        n.supported_commands,
        vec!["SetVolume", "SetAudioStreamIndex"]
    );
    let tracks = deck.item_tracks("jf", "m1").await.unwrap();
    assert_eq!(tracks.len(), 3);
    assert!(tracks.iter().all(|t| t.url.is_none()));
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

#[tokio::test]
async fn prowlarr_indexers_toggle_test_and_search() {
    let s = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/api/v1/indexer"))
        .and(header("X-Api-Key", "key"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([
            {"id": 2, "name": "Zeta", "enable": true, "protocol": "usenet", "privacy": "private", "priority": 25},
            {"id": 1, "name": "Alpha", "enable": false, "protocol": "torrent", "privacy": "public", "priority": 10}
        ])))
        .mount(&s)
        .await;
    Mock::given(method("GET"))
        .and(path("/api/v1/indexerstatus"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([
            {"indexerId": 2, "disabledTill": "2999-01-01T00:00:00Z", "mostRecentFailure": "2024-01-02T03:04:05Z"}
        ])))
        .mount(&s)
        .await;
    // Stats failing must not break the list.
    Mock::given(method("GET"))
        .and(path("/api/v1/indexerstats"))
        .respond_with(ResponseTemplate::new(500))
        .mount(&s)
        .await;
    Mock::given(method("GET"))
        .and(path("/api/v1/indexer/1"))
        .respond_with(ResponseTemplate::new(200).set_body_json(
            json!({"id": 1, "name": "Alpha", "enable": false, "fields": [{"name": "baseUrl"}]}),
        ))
        .mount(&s)
        .await;
    Mock::given(method("PUT"))
        .and(path("/api/v1/indexer/1"))
        .and(body_string_contains("\"enable\":true"))
        .and(body_string_contains("baseUrl"))
        .respond_with(ResponseTemplate::new(202).set_body_json(json!({"id": 1})))
        .expect(1)
        .mount(&s)
        .await;
    Mock::given(method("POST"))
        .and(path("/api/v1/indexer/testall"))
        .respond_with(ResponseTemplate::new(400).set_body_json(json!([
            {"id": 1, "isValid": true, "validationFailures": []},
            {"id": 2, "isValid": false, "validationFailures": [{"errorMessage": "Unable to connect"}]}
        ])))
        .mount(&s)
        .await;
    Mock::given(method("GET"))
        .and(path("/api/v1/search"))
        .and(query_param("query", "night owl"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([
            {"guid": "old", "indexerId": 2, "title": "Night.Owl.2019", "size": 100, "protocol": "usenet",
             "indexer": "Zeta", "ageHours": 900.5, "categories": [{"id": 2000, "name": "Movies"}]},
            {"guid": "new", "indexerId": 1, "title": "Night.Owl.2024", "size": 200, "protocol": "torrent",
             "indexer": "Alpha", "age": 1, "seeders": 12, "categories": [{"id": 5000, "name": "TV/HD"}]}
        ])))
        .mount(&s)
        .await;
    Mock::given(method("POST"))
        .and(path("/api/v1/search"))
        .and(body_string_contains("\"guid\":\"new\""))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({})))
        .expect(1)
        .mount(&s)
        .await;

    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("prowlarr", ServiceKind::Prowlarr, &s.uri())])
        .unwrap();

    let res = deck.indexers().await;
    assert!(res.errors.is_empty(), "{:?}", res.errors);
    let names: Vec<_> = res.indexers.iter().map(|i| i.name.as_str()).collect();
    assert_eq!(names, ["Alpha", "Zeta"], "sorted by priority");
    let zeta = &res.indexers[1];
    assert_eq!(zeta.protocol, Some(TransferProtocol::Usenet));
    assert!(zeta.disabled_until.is_some());
    assert_eq!(zeta.last_failure, Some(1_704_164_645));
    assert_eq!(zeta.queries, 0);

    deck.set_indexer_enabled(&res.indexers[0], true)
        .await
        .unwrap();

    let tests = deck.test_indexers("prowlarr").await.unwrap();
    assert_eq!(tests.len(), 2);
    assert!(tests[0].ok);
    assert_eq!(tests[1].indexer_id, "prowlarr:2");
    assert_eq!(tests[1].message.as_deref(), Some("Unable to connect"));

    let found = deck
        .indexer_search("prowlarr", " night owl ", &[], 0)
        .await
        .unwrap();
    assert_eq!(found[0].guid, "new", "newest first");
    assert_eq!(found[0].quality, "TV/HD");
    assert_eq!(found[0].age_hours, 24);
    assert_eq!(found[0].seeders, Some(12));
    assert_eq!(found[1].age_hours, 900);
    deck.grab(&found[0]).await.unwrap();
}

#[tokio::test]
async fn jellyseerr_requests_discover_and_actions() {
    let s = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/api/v1/request"))
        .and(query_param("take", "3"))
        .and(header("X-Api-Key", "key"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({
            "pageInfo": {"results": 4},
            "results": [
                {"id": 10, "status": 2, "type": "movie", "createdAt": "2024-01-03T00:00:00.000Z",
                 "media": {"tmdbId": 550, "mediaType": "movie", "status": 3},
                 "requestedBy": {"displayName": "Riley"}, "is4k": false},
                {"id": 11, "status": 1, "type": "tv", "createdAt": "2024-01-01T00:00:00.000Z",
                 "media": {"tmdbId": 1399, "mediaType": "tv", "status": 2},
                 "seasons": [{"seasonNumber": 1}, {"seasonNumber": 2}],
                 "requestedBy": {"username": "sam"}, "is4k": true},
                {"id": 12, "status": 5, "type": "movie", "createdAt": "2023-12-01T00:00:00.000Z",
                 "media": {"tmdbId": 999, "mediaType": "movie", "status": 5},
                 "requestedBy": {}}
            ]
        })))
        .mount(&s)
        .await;
    Mock::given(method("GET"))
        .and(path("/api/v1/movie/550"))
        .respond_with(ResponseTemplate::new(200).set_body_json(
            json!({"id": 550, "title": "Night Owl", "releaseDate": "1999-10-15", "posterPath": "/p.jpg"}),
        ))
        .mount(&s)
        .await;
    Mock::given(method("GET"))
        .and(path("/api/v1/tv/1399"))
        .respond_with(ResponseTemplate::new(200).set_body_json(
            json!({"id": 1399, "name": "Harbor Lights", "firstAirDate": "2011-04-17"}),
        ))
        .mount(&s)
        .await;
    // Movie 999 has no details mock: the request still shows, with a fallback title.
    Mock::given(method("POST"))
        .and(path("/api/v1/request/11/approve"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({})))
        .expect(1)
        .mount(&s)
        .await;
    Mock::given(method("POST"))
        .and(path("/api/v1/request/10/decline"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({})))
        .expect(1)
        .mount(&s)
        .await;
    Mock::given(method("DELETE"))
        .and(path("/api/v1/request/12"))
        .respond_with(ResponseTemplate::new(204))
        .expect(1)
        .mount(&s)
        .await;
    Mock::given(method("GET"))
        .and(path("/api/v1/search"))
        .and(query_param("query", "night owl"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({
            "results": [
                {"id": 550, "mediaType": "movie", "title": "Night Owl", "releaseDate": "1999-10-15",
                 "mediaInfo": {"status": 5}},
                {"id": 7, "mediaType": "person", "name": "Someone"},
                {"id": 8, "mediaType": "tv", "name": "Night Owls", "firstAirDate": "", "posterPath": "/x.jpg"}
            ]
        })))
        .mount(&s)
        .await;
    Mock::given(method("POST"))
        .and(path("/api/v1/request"))
        .and(body_string_contains("\"mediaType\":\"tv\""))
        .and(body_string_contains("\"seasons\":\"all\""))
        .respond_with(ResponseTemplate::new(201).set_body_json(json!({"id": 13})))
        .expect(1)
        .mount(&s)
        .await;

    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("seerr", ServiceKind::Jellyseerr, &s.uri())])
        .unwrap();

    let res = deck.requests(3).await;
    assert!(res.errors.is_empty(), "{:?}", res.errors);
    assert!(res.has_more, "four on the server, three asked for");
    let ids: Vec<_> = res.requests.iter().map(|r| r.native_id).collect();
    assert_eq!(ids, [11, 10, 12], "pending first, then newest");
    let tv = &res.requests[0];
    assert_eq!(tv.title, "Harbor Lights");
    assert_eq!(tv.kind, MediaKind::Series);
    assert_eq!(tv.status, RequestStatus::Pending);
    assert_eq!(tv.availability, Availability::Pending);
    assert_eq!(tv.seasons, [1, 2]);
    assert_eq!(tv.requested_by, "sam");
    assert!(tv.is_4k);
    let movie = &res.requests[1];
    assert_eq!(movie.title, "Night Owl");
    assert_eq!(movie.year, Some(1999));
    assert_eq!(
        movie.poster_url.as_deref(),
        Some("https://image.tmdb.org/t/p/w342/p.jpg")
    );
    assert_eq!(movie.availability, Availability::Processing);
    assert_eq!(res.requests[2].title, "TMDB 999");
    assert_eq!(res.requests[2].status, RequestStatus::Completed);

    deck.approve_request(tv).await.unwrap();
    deck.decline_request(movie).await.unwrap();
    deck.delete_request(&res.requests[2]).await.unwrap();

    let found = deck.discover("seerr", "night owl", false).await.unwrap();
    assert_eq!(found.len(), 2, "people are skipped");
    assert_eq!(found[0].availability, Availability::Available);
    assert_eq!(found[1].year, None);
    deck.request_media(&found[1], None, false).await.unwrap();
}

#[tokio::test]
async fn activity_reports_grabs_imports_and_failures_after_since() {
    let s = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/api/v3/history/since"))
        .and(query_param("date", "2024-01-01T00:00:00Z"))
        .and(query_param("includeSeries", "true"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([
            {"id": 3, "eventType": "downloadFolderImported", "date": "2024-01-01T02:00:00Z",
             "sourceTitle": "Severance.S02E03", "quality": {"quality": {"name": "WEBDL-1080p"}},
             "series": {"title": "Severance", "images": [{"coverType": "poster", "remoteUrl": "https://img/p.jpg"}]},
             "episode": {"seasonNumber": 2, "episodeNumber": 3, "title": "Who Is Alive?"}},
            {"id": 2, "eventType": "grabbed", "date": "2024-01-01T01:00:00Z", "sourceTitle": "Unknown.Release"},
            {"id": 4, "eventType": "episodeFileRenamed", "date": "2024-01-01T03:00:00Z"},
            {"id": 5, "eventType": "downloadFailed", "date": "2024-01-01T00:00:00Z", "sourceTitle": "At.Since"}
        ])))
        .mount(&s)
        .await;

    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("sonarr", ServiceKind::Sonarr, &s.uri())])
        .unwrap();
    let res = deck.activity(1_704_067_200).await;
    assert!(res.errors.is_empty(), "{:?}", res.errors);
    assert_eq!(
        res.events.len(),
        2,
        "renames and events at `since` are dropped"
    );
    assert_eq!(res.events[0].kind, ActivityKind::Grabbed);
    assert_eq!(res.events[0].title, "Unknown.Release");
    let imp = &res.events[1];
    assert_eq!(imp.id, "sonarr:h3");
    assert_eq!(imp.kind, ActivityKind::Imported);
    assert_eq!(imp.title, "Severance");
    assert_eq!(imp.subtitle.as_deref(), Some("S02E03 · Who Is Alive?"));
    assert_eq!(imp.quality.as_deref(), Some("WEBDL-1080p"));
    assert_eq!(imp.poster_url.as_deref(), Some("https://img/p.jpg"));
}

#[tokio::test]
async fn retry_import_scans_the_download_folder_in_sonarr() {
    let s = sonarr().await;
    Mock::given(method("POST"))
        .and(path("/api/v3/command"))
        .and(body_string_contains("DownloadedEpisodesScan"))
        .and(body_string_contains(
            "/downloads/Severance.S02E03.1080p.WEB",
        ))
        .and(body_string_contains("ABC123"))
        .respond_with(ResponseTemplate::new(201).set_body_json(json!({"id": 1})))
        .expect(1)
        .mount(&s)
        .await;
    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("sonarr", ServiceKind::Sonarr, &s.uri())])
        .unwrap();
    let queue = deck.queue(false).await;
    deck.retry_import(&queue.items[0]).await.unwrap();
}

async fn json_get(s: &MockServer, p: &str, body: serde_json::Value) {
    Mock::given(method("GET"))
        .and(path(p))
        .respond_with(ResponseTemplate::new(200).set_body_json(body))
        .mount(s)
        .await;
}

#[tokio::test]
async fn discover_home_marks_jellyseerr_rows_against_sonarr_and_radarr() {
    let seerr = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/api/v1/discover/trending"))
        .and(query_param("page", "1"))
        .and(header("X-Api-Key", "key"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({
            "page": 1, "totalPages": 1, "results": [
                {"id": 550, "mediaType": "movie", "title": "Night Owl", "releaseDate": "1999-10-15",
                 "posterPath": "/p.jpg", "backdropPath": "/b.jpg", "voteAverage": 8.4},
                {"id": 1399, "mediaType": "tv", "name": "Harbor Lights", "firstAirDate": "2011-04-17",
                 "mediaInfo": {"tvdbId": 121361, "status": 5}},
                {"id": 7, "mediaType": "person", "name": "Someone"},
                {"id": 600, "mediaType": "movie", "title": "Glasswork", "mediaInfo": {"status": 2}},
                {"id": 601, "mediaType": "movie", "title": "Copper Sun", "voteAverage": 0}
            ]
        })))
        .mount(&seerr)
        .await;
    json_get(
        &seerr,
        "/api/v1/discover/movies",
        json!({"results": [{"id": 601, "mediaType": "movie", "title": "Copper Sun"}]}),
    )
    .await;
    // Every other row 404s: it's left out, and the screen still works.

    let sonarr = MockServer::start().await;
    json_get(
        &sonarr,
        "/api/v3/series",
        json!([{"id": 1, "title": "Harbor Lights", "tvdbId": 121361, "tmdbId": 0,
                "statistics": {"episodeFileCount": 3, "episodeCount": 10}}]),
    )
    .await;
    json_get(
        &sonarr,
        "/api/v3/queue",
        json!({"records": [{"id": 42, "title": "Harbor.Lights.S01E04", "status": "downloading",
                            "seriesId": 1, "size": 10.0, "sizeleft": 5.0}]}),
    )
    .await;

    let radarr = MockServer::start().await;
    json_get(
        &radarr,
        "/api/v3/movie",
        json!([{"id": 5, "title": "Night Owl", "tmdbId": 550, "hasFile": true}]),
    )
    .await;
    json_get(&radarr, "/api/v3/queue", json!({"records": []})).await;
    Mock::given(method("GET"))
        .and(path("/api/v3/importlist/movie"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([])))
        .expect(0)
        .mount(&radarr)
        .await;

    let deck = ArrDeck::new();
    deck.set_services(vec![
        cfg("seerr", ServiceKind::Jellyseerr, &seerr.uri()),
        cfg("sonarr", ServiceKind::Sonarr, &sonarr.uri()),
        cfg("radarr", ServiceKind::Radarr, &radarr.uri()),
    ])
    .unwrap();

    let res = deck.discover_home(false).await;
    assert!(res.errors.is_empty(), "{:?}", res.errors);
    let ids: Vec<_> = res.rows.iter().map(|r| r.id.as_str()).collect();
    assert_eq!(
        ids,
        ["trending", "popular-movies"],
        "empty rows are dropped"
    );
    assert_eq!(res.rows[0].title, "Trending now");

    let t = &res.rows[0].items;
    assert_eq!(t.len(), 4, "people are skipped");
    let owl = &t[0];
    assert_eq!(owl.kind, MediaKind::Movie);
    assert_eq!(owl.year, Some(1999));
    assert_eq!(owl.rating, Some(8.4));
    assert_eq!(
        owl.backdrop_url.as_deref(),
        Some("https://image.tmdb.org/t/p/w1280/b.jpg")
    );
    assert_eq!(owl.state, DiscoverState::Available, "Radarr has the file");
    assert_eq!(owl.library_id.as_deref(), Some("radarr:5"));
    assert_eq!(owl.seerr_id.as_deref(), Some("seerr"));

    let harbor = &t[1];
    assert_eq!(harbor.kind, MediaKind::Series);
    assert_eq!(harbor.tvdb_id, Some(121361));
    assert_eq!(
        harbor.state,
        DiscoverState::Downloading,
        "matched by TVDB id, and in Sonarr's queue"
    );
    assert_eq!(harbor.library_id.as_deref(), Some("sonarr:1"));

    assert_eq!(t[2].state, DiscoverState::Requested);
    assert_eq!(t[2].library_id, None);
    assert_eq!(t[3].state, DiscoverState::Missing);
    assert_eq!(t[3].rating, None);
}

#[tokio::test]
async fn discover_home_falls_back_to_radarr_lists() {
    let radarr = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/api/v3/importlist/movie"))
        .and(query_param("includeTrending", "true"))
        .and(query_param("includePopular", "true"))
        .and(query_param("includeRecommendations", "true"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([
            {"tmdbId": 700, "title": "Nightjar", "year": 2024, "isTrending": true, "isPopular": true,
             "isExisting": true, "remotePoster": "https://img/700.jpg",
             "images": [{"coverType": "fanart", "remoteUrl": "https://img/700-fan.jpg"}],
             "ratings": {"tmdb": {"value": 7.5, "votes": 100}}},
            {"tmdbId": 701, "title": "Harbor Point", "year": 2011, "isRecommendation": true,
             "ratings": {"value": 6.1}},
            {"tmdbId": 702, "title": "Excluded", "isTrending": true, "isExcluded": true},
            {"tmdbId": 703, "title": "The Last Lighthouse", "year": 2018, "lists": [1]}
        ])))
        .expect(1)
        .mount(&radarr)
        .await;
    json_get(
        &radarr,
        "/api/v3/movie",
        json!([{"id": 9, "title": "Nightjar", "tmdbId": 700, "hasFile": false}]),
    )
    .await;
    json_get(&radarr, "/api/v3/queue", json!({"records": []})).await;

    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("radarr", ServiceKind::Radarr, &radarr.uri())])
        .unwrap();
    let res = deck.discover_home(false).await;
    assert!(res.errors.is_empty(), "{:?}", res.errors);
    let ids: Vec<_> = res.rows.iter().map(|r| r.id.as_str()).collect();
    assert_eq!(
        ids,
        [
            "radarr-trending",
            "radarr-popular",
            "radarr-recommended",
            "radarr-lists"
        ]
    );
    let trending = &res.rows[0].items;
    assert_eq!(trending.len(), 1, "excluded titles are hidden");
    let nightjar = &trending[0];
    assert_eq!(
        nightjar.state,
        DiscoverState::Wanted,
        "in Radarr, no file yet"
    );
    assert_eq!(nightjar.library_id.as_deref(), Some("radarr:9"));
    assert_eq!(nightjar.rating, Some(7.5));
    assert_eq!(nightjar.poster_url.as_deref(), Some("https://img/700.jpg"));
    assert_eq!(
        nightjar.backdrop_url.as_deref(),
        Some("https://img/700-fan.jpg")
    );
    assert_eq!(res.rows[1].items[0].tmdb_id, 700);
    assert_eq!(res.rows[2].items[0].rating, Some(6.1));
    assert_eq!(res.rows[2].items[0].state, DiscoverState::Missing);
    assert_eq!(res.rows[3].items[0].title, "The Last Lighthouse");
}

#[tokio::test]
async fn discover_home_adds_tvmaze_shows_for_sonarr_without_jellyseerr() {
    let radarr = MockServer::start().await;
    json_get(
        &radarr,
        "/api/v3/importlist/movie",
        json!([{"tmdbId": 700, "title": "Nightjar", "year": 2024, "isTrending": true},
               {"tmdbId": 701, "title": "Harbor Point", "isPopular": true}]),
    )
    .await;
    json_get(&radarr, "/api/v3/movie", json!([])).await;
    json_get(&radarr, "/api/v3/queue", json!({"records": []})).await;

    let sonarr = MockServer::start().await;
    json_get(
        &sonarr,
        "/api/v3/series",
        json!([{"id": 3, "title": "Lowlight", "tvdbId": 9001,
                "statistics": {"episodeFileCount": 2}}]),
    )
    .await;
    json_get(&sonarr, "/api/v3/queue", json!({"records": []})).await;

    let tvmaze = MockServer::start().await;
    json_get(
        &tvmaze,
        "/schedule/web",
        json!([
            {"airdate": "2026-12-04", "_embedded": {"show": {
                "id": 1, "name": "Lowlight", "premiered": "2026-10-01", "weight": 90,
                "externals": {"thetvdb": 9001}, "rating": {"average": 8.3},
                "image": {"medium": "https://tvm/m1.jpg", "original": "https://tvm/o1.jpg"},
                "summary": "<p><b>Lowlight</b> follows paramedics.</p>"}}},
            {"airdate": "2026-12-04", "_embedded": {"show": {
                "id": 1, "name": "Lowlight", "weight": 90, "externals": {"thetvdb": 9001}}}},
            {"airdate": "2026-12-04", "_embedded": {"show": {
                "id": 2, "name": "No TVDB", "weight": 100, "externals": {}}}}
        ]),
    )
    .await;
    Mock::given(method("GET"))
        .and(path("/schedule"))
        .and(query_param("country", "US"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([
            {"airdate": "2026-12-04", "show": {
                "id": 3, "name": "Copper Coast", "premiered": "2015-01-01", "weight": 99,
                "externals": {"thetvdb": 9002}}}
        ])))
        .mount(&tvmaze)
        .await;

    let deck = ArrDeck::new().with_tvmaze_base(&tvmaze.uri());
    deck.set_services(vec![
        cfg("radarr", ServiceKind::Radarr, &radarr.uri()),
        cfg("sonarr", ServiceKind::Sonarr, &sonarr.uri()),
    ])
    .unwrap();
    let res = deck.discover_home(false).await;
    assert!(res.errors.is_empty(), "{:?}", res.errors);
    let ids: Vec<_> = res.rows.iter().map(|r| r.id.as_str()).collect();
    assert_eq!(
        ids,
        [
            "radarr-trending",
            "tvmaze-popular",
            "tvmaze-new",
            "radarr-popular"
        ],
        "TV rows sit right after the first movie row"
    );
    let popular = &res.rows[1].items;
    let titles: Vec<_> = popular.iter().map(|t| t.title.as_str()).collect();
    assert_eq!(
        titles,
        ["Copper Coast", "Lowlight"],
        "by weight, once each, TVDB only"
    );
    let lowlight = &popular[1];
    assert_eq!(lowlight.kind, MediaKind::Series);
    assert_eq!(lowlight.tvdb_id, Some(9001));
    assert_eq!(lowlight.year, Some(2026));
    assert_eq!(lowlight.rating, Some(8.3));
    assert_eq!(lowlight.poster_url.as_deref(), Some("https://tvm/o1.jpg"));
    assert_eq!(
        lowlight.overview.as_deref(),
        Some("Lowlight follows paramedics.")
    );
    assert_eq!(
        lowlight.state,
        DiscoverState::Available,
        "Sonarr has it, by TVDB id"
    );
    assert_eq!(lowlight.library_id.as_deref(), Some("sonarr:3"));
    let fresh: Vec<_> = res.rows[2].items.iter().map(|t| t.title.as_str()).collect();
    assert_eq!(fresh, ["Lowlight"], "premiered in the last six months");
}

#[tokio::test]
async fn discover_home_leaves_out_tv_rows_when_tvmaze_fails() {
    let radarr = MockServer::start().await;
    json_get(
        &radarr,
        "/api/v3/importlist/movie",
        json!([{"tmdbId": 700, "title": "Nightjar", "isTrending": true}]),
    )
    .await;
    json_get(&radarr, "/api/v3/movie", json!([])).await;
    json_get(&radarr, "/api/v3/queue", json!({"records": []})).await;
    let sonarr = MockServer::start().await;
    json_get(&sonarr, "/api/v3/series", json!([])).await;
    json_get(&sonarr, "/api/v3/queue", json!({"records": []})).await;
    let tvmaze = MockServer::start().await; // every request 404s

    let deck = ArrDeck::new().with_tvmaze_base(&tvmaze.uri());
    deck.set_services(vec![
        cfg("radarr", ServiceKind::Radarr, &radarr.uri()),
        cfg("sonarr", ServiceKind::Sonarr, &sonarr.uri()),
    ])
    .unwrap();
    let res = deck.discover_home(false).await;
    assert!(
        res.errors.is_empty(),
        "TVmaze isn't one of the user's services"
    );
    let ids: Vec<_> = res.rows.iter().map(|r| r.id.as_str()).collect();
    assert_eq!(ids, ["radarr-trending"]);
}

fn discovered(kind: MediaKind, tmdb_id: i64, title: &str) -> DiscoverTitle {
    DiscoverTitle {
        kind,
        tmdb_id,
        tvdb_id: None,
        title: title.into(),
        year: Some(2024),
        overview: None,
        poster_url: None,
        backdrop_url: None,
        rating: None,
        genres: Vec::new(),
        certification: None,
        original_language: None,
        release_date: None,
        popularity: None,
        state: DiscoverState::Missing,
        library_id: None,
        seerr_id: Some("seerr".into()),
    }
}

#[tokio::test]
async fn discover_lookup_then_add_monitors_and_searches() {
    let radarr = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/api/v3/movie/lookup/tmdb"))
        .and(query_param("tmdbId", "601"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({
            "title": "Copper Sun", "year": 2024, "tmdbId": 601,
            "images": [{"coverType": "poster", "remoteUrl": "https://img/601.jpg"}]
        })))
        .mount(&radarr)
        .await;
    Mock::given(method("POST"))
        .and(path("/api/v3/movie"))
        .and(body_string_contains("\"searchForMovie\":true"))
        .and(body_string_contains("\"monitored\":true"))
        .and(body_string_contains("\"tmdbId\":601"))
        .respond_with(
            ResponseTemplate::new(201).set_body_json(
                json!({"id": 12, "title": "Copper Sun", "year": 2024, "tmdbId": 601}),
            ),
        )
        .expect(1)
        .mount(&radarr)
        .await;

    let seerr = MockServer::start().await;
    json_get(
        &seerr,
        "/api/v1/tv/1400",
        json!({"id": 1400, "name": "Quiet Orbit", "externalIds": {"tvdbId": 999}}),
    )
    .await;
    let sonarr = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/api/v3/series/lookup"))
        .and(query_param("term", "tvdb:999"))
        .respond_with(
            ResponseTemplate::new(200)
                .set_body_json(json!([{"title": "Quiet Orbit", "year": 2024, "tvdbId": 999}])),
        )
        .mount(&sonarr)
        .await;
    Mock::given(method("POST"))
        .and(path("/api/v3/series"))
        .and(body_string_contains("\"searchForMissingEpisodes\":true"))
        .and(body_string_contains("\"monitor\":\"all\""))
        .and(body_string_contains("\"tvdbId\":999"))
        .respond_with(
            ResponseTemplate::new(201)
                .set_body_json(json!({"id": 3, "title": "Quiet Orbit", "tvdbId": 999})),
        )
        .expect(1)
        .mount(&sonarr)
        .await;

    let deck = ArrDeck::new();
    deck.set_services(vec![
        cfg("radarr", ServiceKind::Radarr, &radarr.uri()),
        cfg("sonarr", ServiceKind::Sonarr, &sonarr.uri()),
        cfg("seerr", ServiceKind::Jellyseerr, &seerr.uri()),
    ])
    .unwrap();
    let request = AddRequest {
        quality_profile_id: 1,
        metadata_profile_id: None,
        root_folder_path: "/data".into(),
        monitored: true,
        search_now: true,
        monitor: None,
        minimum_availability: None,
    };

    let movie = discovered(MediaKind::Movie, 601, "Copper Sun");
    let found = deck.discover_lookup("radarr", &movie).await.unwrap();
    assert_eq!(found.service_id, "radarr");
    assert_eq!(found.poster_url.as_deref(), Some("https://img/601.jpg"));
    assert!(!found.already_added);
    let added = deck.add(&found, &request).await.unwrap();
    assert_eq!(added.id, "radarr:12");

    // The listing had no TVDB id, so it comes from Jellyseerr's details.
    let show = discovered(MediaKind::Series, 1400, "Quiet Orbit");
    let found = deck.discover_lookup("sonarr", &show).await.unwrap();
    assert_eq!(found.remote_id, "999");
    deck.add(&found, &request).await.unwrap();

    let err = deck.discover_lookup("sonarr", &movie).await.unwrap_err();
    assert!(matches!(err, ArrError::Unsupported { .. }), "{err:?}");

    // No TVDB id anywhere and two same-named shows without years: don't guess.
    Mock::given(method("GET"))
        .and(path("/api/v3/series/lookup"))
        .and(query_param("term", "Echo"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([
            {"title": "Echo", "tvdbId": 1},
            {"title": "Echo", "tvdbId": 2}
        ])))
        .mount(&sonarr)
        .await;
    let mut echo = discovered(MediaKind::Series, 1500, "Echo");
    echo.year = None;
    let err = deck.discover_lookup("sonarr", &echo).await.unwrap_err();
    assert!(matches!(err, ArrError::NotFound { .. }), "{err:?}");
}

#[tokio::test]
async fn add_options_reach_the_arrs_and_metadata_comes_back() {
    let sonarr = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/api/v3/series"))
        .and(body_string_contains("\"monitor\":\"latestSeason\""))
        .respond_with(ResponseTemplate::new(201).set_body_json(json!({
            "id": 3, "title": "Quiet Orbit", "genres": ["Drama"], "certification": "TV-14",
            "originalLanguage": {"id": 1, "name": "English"}, "ratings": {"value": 8.1}
        })))
        .expect(1)
        .mount(&sonarr)
        .await;
    let radarr = MockServer::start().await;
    Mock::given(method("POST"))
        .and(path("/api/v3/movie"))
        .and(body_string_contains(
            "\"minimumAvailability\":\"announced\"",
        ))
        .respond_with(ResponseTemplate::new(201).set_body_json(json!({
            "id": 4, "title": "Copper Sun", "ratings": {"tmdb": {"value": 7.0}}
        })))
        .expect(1)
        .mount(&radarr)
        .await;
    let deck = ArrDeck::new();
    deck.set_services(vec![
        cfg("sonarr", ServiceKind::Sonarr, &sonarr.uri()),
        cfg("radarr", ServiceKind::Radarr, &radarr.uri()),
    ])
    .unwrap();
    let request = AddRequest {
        quality_profile_id: 1,
        metadata_profile_id: None,
        root_folder_path: "/data".into(),
        monitored: true,
        search_now: false,
        monitor: Some("latestSeason".into()),
        minimum_availability: Some("announced".into()),
    };
    let result = |service: &str, kind| SearchResult {
        service_id: service.into(),
        kind,
        title: "x".into(),
        year: None,
        overview: None,
        poster_url: None,
        remote_id: "1".into(),
        already_added: false,
        genres: Vec::new(),
        certification: None,
        original_language: None,
        rating: None,
        runtime_mins: None,
        status: None,
        payload: "{\"minimumAvailability\":\"tba\"}".into(),
    };
    let show = deck
        .add(&result("sonarr", MediaKind::Series), &request)
        .await
        .unwrap();
    assert_eq!(show.genres, ["Drama"]);
    assert_eq!(show.certification.as_deref(), Some("TV-14"));
    assert_eq!(show.original_language.as_deref(), Some("English"));
    assert_eq!(show.rating, Some(8.1));
    let movie = deck
        .add(&result("radarr", MediaKind::Movie), &request)
        .await
        .unwrap();
    assert_eq!(movie.rating, Some(7.0));
}

#[tokio::test]
async fn requests_only_the_chosen_season_and_drops_adult_results() {
    let seerr = MockServer::start().await;
    json_get(
        &seerr,
        "/api/v1/search",
        json!({"results": [
            {"id": 1, "mediaType": "movie", "title": "Blue", "adult": true},
            {"id": 1400, "mediaType": "tv", "name": "Quiet Orbit", "originalLanguage": "en"}
        ]}),
    )
    .await;
    json_get(
        &seerr,
        "/api/v1/tv/1400",
        json!({"id": 1400, "seasons": [{"seasonNumber": 0}, {"seasonNumber": 1}, {"seasonNumber": 3}]}),
    )
    .await;
    Mock::given(method("POST"))
        .and(path("/api/v1/request"))
        .and(body_string_contains("\"seasons\":[3]"))
        .respond_with(ResponseTemplate::new(201).set_body_json(json!({})))
        .expect(1)
        .mount(&seerr)
        .await;
    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("seerr", ServiceKind::Jellyseerr, &seerr.uri())])
        .unwrap();
    let found = deck.discover("seerr", "x", false).await.unwrap();
    assert_eq!(found.len(), 1);
    assert_eq!(found[0].original_language.as_deref(), Some("English"));
    deck.request_media(&found[0], Some("latest"), false)
        .await
        .unwrap();
}

#[tokio::test]
async fn wanted_lists_missing_and_below_cutoff() {
    let radarr = MockServer::start().await;
    json_get(
        &radarr,
        "/api/v3/movie",
        json!([
            {"id": 1, "title": "Gone", "monitored": true, "hasFile": false},
            {"id": 2, "title": "Later", "monitored": true, "hasFile": false, "isAvailable": false},
            {"id": 3, "title": "Low", "monitored": true, "hasFile": true,
             "movieFile": {"qualityCutoffNotMet": true}},
            {"id": 4, "title": "Ignored", "monitored": false, "hasFile": false}
        ]),
    )
    .await;
    let sonarr = MockServer::start().await;
    json_get(
        &sonarr,
        "/api/v3/wanted/missing",
        json!({"records": [{
            "id": 9, "seasonNumber": 1, "episodeNumber": 4, "title": "Undertow",
            "airDateUtc": "2024-01-02T00:00:00Z", "series": {"title": "Harbor Lights"}
        }]}),
    )
    .await;
    json_get(&sonarr, "/api/v3/wanted/cutoff", json!({"records": []})).await;
    let deck = ArrDeck::new();
    deck.set_services(vec![
        cfg("radarr", ServiceKind::Radarr, &radarr.uri()),
        cfg("sonarr", ServiceKind::Sonarr, &sonarr.uri()),
    ])
    .unwrap();
    let missing = deck.wanted(false).await;
    assert!(missing.errors.is_empty());
    let titles: Vec<_> = missing.items.iter().map(|i| i.title.as_str()).collect();
    assert_eq!(titles, ["Harbor Lights", "Gone"]);
    assert_eq!(missing.items[0].subtitle, "S01E04 · Undertow");
    let low = deck.wanted(true).await;
    assert!(low.errors.is_empty());
    assert_eq!(low.items.len(), 1);
    assert_eq!(low.items[0].target_id, 3);
}

// -- Home / remote addresses --------------------------------------------------

/// A local address nothing listens on, so connecting fails immediately.
fn dead_url() -> String {
    let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    format!("http://{}", l.local_addr().unwrap())
}

fn dual(home: &str, remote: &str) -> ServiceConfig {
    let mut c = cfg("x", ServiceKind::Sonarr, home);
    c.remote_url = Some(remote.into());
    c
}

async fn with_status(s: &MockServer) {
    Mock::given(method("GET"))
        .and(path("/api/v3/system/status"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"version": "4.0.11"})))
        .mount(s)
        .await;
}

#[test]
fn legacy_single_url_config_still_loads() {
    let old = r#"{"id":"a","kind":"sonarr","name":"S","base_url":"http://nas:8989","api_key":"k"}"#;
    let c: ServiceConfig = serde_json::from_str(old).unwrap();
    assert_eq!(c.base_url, "http://nas:8989");
    assert_eq!(c.remote_url, None);

    let both = r#"{"id":"a","kind":"sonarr","name":"S","base_url":"http://nas:8989","remote_url":"http://100.64.0.1:8989","api_key":"k"}"#;
    let c: ServiceConfig = serde_json::from_str(both).unwrap();
    assert_eq!(c.remote_url.as_deref(), Some("http://100.64.0.1:8989"));
}

#[test]
fn example_config_parses() {
    #[derive(serde::Deserialize)]
    struct File {
        services: Vec<ServiceConfig>,
    }
    let f: File = serde_json::from_str(include_str!("../../../arrdeck.example.json")).unwrap();
    assert!(!f.services.is_empty());
    assert!(f.services.iter().any(|s| s.remote_url.is_some()));
    ArrDeck::new().set_services(f.services).unwrap();
}

#[test]
fn rejects_invalid_remote_url() {
    let deck = ArrDeck::new();
    let mut c = dual("http://localhost:8989", "ftp://nas");
    assert!(deck.set_services(vec![c.clone()]).is_err());
    c.remote_url = Some("   ".into());
    deck.set_services(vec![c]).unwrap();
}

#[tokio::test]
async fn home_is_used_when_reachable() {
    let home = sonarr().await;
    let remote = sonarr().await;
    let deck = ArrDeck::new();
    deck.set_services(vec![dual(&home.uri(), &remote.uri())])
        .unwrap();
    let r = deck.resolve_addresses().await;
    assert_eq!(r[0].kind, AddressKind::Home);
    deck.library(None).await;
    assert!(remote.received_requests().await.unwrap().is_empty());
    assert!(!home.received_requests().await.unwrap().is_empty());
}

#[tokio::test]
async fn falls_back_to_remote_when_home_unreachable() {
    let remote = sonarr().await;
    with_status(&remote).await;
    let c = dual(&dead_url(), &remote.uri());
    let deck = ArrDeck::new();
    deck.set_services(vec![c.clone()]).unwrap();
    let r = deck.resolve_addresses().await;
    assert_eq!(r[0].kind, AddressKind::Remote);
    let lib = deck.library(None).await;
    assert_eq!(lib.items.len(), 1);
    assert!(lib.errors.is_empty());

    let info = ArrDeck::test_connection(c).await.unwrap();
    assert_eq!(info.address, AddressKind::Remote);
}

#[tokio::test]
async fn requests_fail_over_without_an_explicit_resolve() {
    let remote = sonarr().await;
    let deck = ArrDeck::new();
    deck.set_services(vec![dual(&dead_url(), &remote.uri())])
        .unwrap();
    let lib = deck.library(None).await;
    assert_eq!(lib.items.len(), 1);
    assert!(lib.errors.is_empty());
}

#[tokio::test]
async fn switches_back_home_on_next_resolve() {
    let remote = sonarr().await;
    // Home starts dead, then "comes up" on the same port.
    let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let port = l.local_addr().unwrap().port();
    drop(l);
    let home_url = format!("http://127.0.0.1:{port}");
    let deck = ArrDeck::new();
    deck.set_services(vec![dual(&home_url, &remote.uri())])
        .unwrap();
    assert_eq!(deck.resolve_addresses().await[0].kind, AddressKind::Remote);

    let home = MockServer::builder()
        .listener(std::net::TcpListener::bind(("127.0.0.1", port)).unwrap())
        .start()
        .await;
    assert_eq!(deck.resolve_addresses().await[0].kind, AddressKind::Home);
    drop(home);
}

#[tokio::test]
async fn http_errors_from_home_do_not_trigger_fallback() {
    let home = MockServer::start().await; // no mocks: answers 404
    let remote = sonarr().await;
    let deck = ArrDeck::new();
    deck.set_services(vec![dual(&home.uri(), &remote.uri())])
        .unwrap();
    assert_eq!(deck.resolve_addresses().await[0].kind, AddressKind::Home);
    let lib = deck.library(None).await;
    assert_eq!(lib.errors.len(), 1);
    assert!(remote.received_requests().await.unwrap().is_empty());
}

#[tokio::test]
async fn single_address_config_reports_home() {
    let s = sonarr().await;
    with_status(&s).await;
    let info = ArrDeck::test_connection(cfg("x", ServiceKind::Sonarr, &s.uri()))
        .await
        .unwrap();
    assert_eq!(info.address, AddressKind::Home);
}

#[tokio::test]
async fn age_ratings_are_looked_up_once_and_only_when_asked() {
    let seerr = MockServer::start().await;
    json_get(
        &seerr,
        "/api/v1/discover/trending",
        json!({"results": [
            {"id": 550, "mediaType": "movie", "title": "Night Owl", "popularity": 12.5},
            {"id": 1399, "mediaType": "tv", "name": "Harbor Lights"},
            {"id": 9, "mediaType": "movie", "title": "No Details"}
        ]}),
    )
    .await;
    Mock::given(method("GET"))
        .and(path("/api/v1/movie/550"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({
            "id": 550, "releases": {"results": [
                {"iso_3166_1": "DE", "release_dates": [{"certification": "18"}]},
                {"iso_3166_1": "US", "release_dates": [{"certification": ""}, {"certification": "R"}]}
            ]}
        })))
        .expect(1)
        .mount(&seerr)
        .await;
    Mock::given(method("GET"))
        .and(path("/api/v1/tv/1399"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({
            "id": 1399, "contentRatings": {"results": [{"iso_3166_1": "US", "rating": "TV-14"}]}
        })))
        .expect(1)
        .mount(&seerr)
        .await;
    // No US rating: remembered too, not asked for again.
    Mock::given(method("GET"))
        .and(path("/api/v1/movie/9"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"id": 9})))
        .expect(1)
        .mount(&seerr)
        .await;
    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("seerr", ServiceKind::Jellyseerr, &seerr.uri())])
        .unwrap();

    let plain = deck.discover_home(false).await;
    assert_eq!(plain.rows[0].items[0].certification, None);
    assert_eq!(plain.rows[0].items[0].popularity, Some(12.5));
    for _ in 0..2 {
        let rated = deck.discover_home(true).await;
        let got: Vec<_> = rated.rows[0]
            .items
            .iter()
            .map(|t| t.certification.as_deref())
            .collect();
        assert_eq!(got, [Some("R"), Some("TV-14"), None]);
    }
}

#[tokio::test]
async fn browse_sends_the_filters_to_jellyseerr() {
    let seerr = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/api/v1/discover/tv"))
        .and(query_param("genre", "10765"))
        .and(query_param("language", "ko"))
        .and(query_param("voteAverageGte", "7"))
        .and(query_param("firstAirDateGte", "2020-01-01"))
        .and(query_param("sortBy", "vote_average.desc"))
        .and(query_param("page", "2"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!({"results": [
            {"id": 5, "mediaType": "tv", "name": "Quiet Orbit", "genreIds": [10765], "originalLanguage": "ko"}
        ]})))
        .expect(1)
        .mount(&seerr)
        .await;
    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("seerr", ServiceKind::Jellyseerr, &seerr.uri())])
        .unwrap();
    let mut q = DiscoverQuery {
        kind: MediaKind::Series,
        genre: "Sci-Fi & Fantasy".into(),
        language: "Korean".into(),
        min_rating: 7,
        since_year: 2020,
        sort: "rating".into(),
    };
    let found = deck.discover_browse("seerr", &q, 2, false).await.unwrap();
    assert_eq!(found[0].title, "Quiet Orbit");
    assert_eq!(found[0].original_language.as_deref(), Some("Korean"));
    // Movies have no such genre, so nothing is asked.
    q.kind = MediaKind::Movie;
    assert!(deck
        .discover_browse("seerr", &q, 1, false)
        .await
        .unwrap()
        .is_empty());
}

#[tokio::test]
async fn requests_in_4k_when_asked() {
    let seerr = MockServer::start().await;
    json_get(
        &seerr,
        "/api/v1/settings/public",
        json!({"movie4kEnabled": true, "series4kEnabled": false}),
    )
    .await;
    json_get(
        &seerr,
        "/api/v1/search",
        json!({"results": [{"id": 1, "mediaType": "movie", "title": "Copper Sun", "genreIds": [18]}]}),
    )
    .await;
    Mock::given(method("POST"))
        .and(path("/api/v1/request"))
        .and(body_string_contains("\"is4k\":true"))
        .respond_with(ResponseTemplate::new(201).set_body_json(json!({})))
        .expect(1)
        .mount(&seerr)
        .await;
    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("seerr", ServiceKind::Jellyseerr, &seerr.uri())])
        .unwrap();
    let options = deck.request_options("seerr").await.unwrap();
    assert!(options.movie_4k && !options.series_4k);
    let found = deck.discover("seerr", "copper", false).await.unwrap();
    assert_eq!(found[0].genres, ["Drama"]);
    deck.request_media(&found[0], None, true).await.unwrap();
}

#[tokio::test]
async fn library_names_profiles_and_tags_and_survives_without_them() {
    let radarr = MockServer::start().await;
    json_get(
        &radarr,
        "/api/v3/movie",
        json!([{"id": 1, "title": "Night Owl", "tmdbId": 550, "qualityProfileId": 4, "tags": [2, 9],
                "rootFolderPath": "/movies", "inCinemas": "2024-01-02T00:00:00Z",
                "digitalRelease": "2024-03-01T00:00:00Z"}]),
    )
    .await;
    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("radarr", ServiceKind::Radarr, &radarr.uri())])
        .unwrap();
    let bare = deck.library(None).await;
    assert!(bare.errors.is_empty(), "{:?}", bare.errors);
    assert_eq!(bare.items[0].quality_profile, None);

    json_get(
        &radarr,
        "/api/v3/qualityprofile",
        json!([{"id": 4, "name": "HD"}]),
    )
    .await;
    json_get(&radarr, "/api/v3/tag", json!([{"id": 2, "label": "kids"}])).await;
    let item = deck.library(None).await.items.remove(0);
    assert_eq!(item.quality_profile.as_deref(), Some("HD"));
    assert_eq!(item.tags, ["kids"]);
    assert_eq!(item.root_folder.as_deref(), Some("/movies"));
    assert_eq!(item.tmdb_id, Some(550));
    assert_eq!(item.release_date, Some(1_704_153_600));
}

#[tokio::test]
async fn jellyfin_lists_titles_with_ids_and_one_new_episode_per_show() {
    let jf = MockServer::start().await;
    json_get(&jf, "/Users/Me", json!({"Id": "me", "Name": "sam"})).await;
    let page = |types: &str, start: Option<&str>, items: Value| {
        let mut m = Mock::given(method("GET"))
            .and(path("/Items"))
            .and(query_param("IncludeItemTypes", types));
        if let Some(start) = start {
            m = m.and(query_param("StartIndex", start));
        }
        m.respond_with(ResponseTemplate::new(200).set_body_json(json!({"Items": items})))
            .mount(&jf)
    };
    page(
        "Movie",
        None,
        json!([{"Id": "m1", "Type": "Movie", "Name": "Night Owl",
            "ProviderIds": {"Tmdb": "550"}, "UserData": {"Played": true}}]),
    )
    .await;
    // A whole show added at once fills the first page.
    let bulk: Vec<_> = (0..100)
        .map(|n| {
            json!({"Id": format!("e{n}"), "Type": "Episode", "Name": "Part",
            "SeriesName": "Harbor Lights", "SeriesId": "hl", "DateCreated": "2024-02-01T00:00:00Z"})
        })
        .collect();
    page("Movie,Episode", Some("0"), json!(bulk)).await;
    page(
        "Movie,Episode",
        Some("100"),
        json!([{"Id": "m1", "Type": "Movie", "Name": "Night Owl", "DateCreated": "2024-01-01T00:00:00Z"}]),
    )
    .await;
    json_get(&jf, "/UserItems/Resume", json!({"Items": []})).await;
    json_get(&jf, "/Shows/NextUp", json!({"Items": []})).await;
    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("jf", ServiceKind::Jellyfin, &jf.uri())])
        .unwrap();
    let lib = deck.jellyfin_library(false).await;
    assert!(lib.errors.is_empty(), "{:?}", lib.errors);
    assert_eq!(lib.items[0].tmdb_id, Some(550));
    assert!(lib.items[0].played);
    let row = deck.continue_watching().await.recently_added;
    let ids: Vec<_> = row.iter().map(|i| i.item_id.as_str()).collect();
    assert_eq!(ids, ["e0", "m1"]);
}

#[tokio::test]
async fn indexer_search_passes_categories_and_offset() {
    let s = MockServer::start().await;
    Mock::given(method("GET"))
        .and(path("/api/v1/search"))
        .and(query_param("categories", "2000"))
        .and(query_param("offset", "100"))
        .respond_with(ResponseTemplate::new(200).set_body_json(json!([])))
        .expect(1)
        .mount(&s)
        .await;
    let deck = ArrDeck::new();
    deck.set_services(vec![cfg("prowlarr", ServiceKind::Prowlarr, &s.uri())])
        .unwrap();
    deck.indexer_search("prowlarr", "owl", &[2000], 100)
        .await
        .unwrap();
}
