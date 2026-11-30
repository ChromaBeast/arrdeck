import '../src/rust/api/models.dart';

extension ServiceKindX on ServiceKind {
  String get label => switch (this) {
    ServiceKind.sonarr => 'Sonarr',
    ServiceKind.radarr => 'Radarr',
    ServiceKind.lidarr => 'Lidarr',
    ServiceKind.qbittorrent => 'qBittorrent',
    ServiceKind.sabnzbd => 'SABnzbd',
    ServiceKind.jellyfin => 'Jellyfin',
  };

  String get blurb => switch (this) {
    ServiceKind.sonarr => 'TV shows',
    ServiceKind.radarr => 'Movies',
    ServiceKind.lidarr => 'Music',
    ServiceKind.qbittorrent => 'Torrent downloads',
    ServiceKind.sabnzbd => 'Usenet downloads',
    ServiceKind.jellyfin => 'Playback and what is on now',
  };

  String get description => switch (this) {
    ServiceKind.sonarr => 'Sonarr finds and downloads TV episodes.',
    ServiceKind.radarr => 'Radarr finds and downloads movies.',
    ServiceKind.lidarr => 'Lidarr finds and downloads music.',
    ServiceKind.qbittorrent => 'qBittorrent downloads torrents.',
    ServiceKind.sabnzbd => 'SABnzbd downloads from Usenet.',
    ServiceKind.jellyfin =>
      'Jellyfin plays your library and shows who is watching.',
  };

  String get defaultPort => switch (this) {
    ServiceKind.sonarr => '8989',
    ServiceKind.radarr => '7878',
    ServiceKind.lidarr => '8686',
    ServiceKind.qbittorrent => '8080',
    ServiceKind.sabnzbd => '8085',
    ServiceKind.jellyfin => '8096',
  };

  bool get usesLogin => this == ServiceKind.qbittorrent;

  String get keyHelp => switch (this) {
    ServiceKind.sonarr ||
    ServiceKind.radarr ||
    ServiceKind.lidarr => 'In $label, open Settings, then General.',
    ServiceKind.sabnzbd => 'In SABnzbd, open Config, General, Security.',
    ServiceKind.jellyfin => 'In Jellyfin, open Dashboard, then API Keys.',
    ServiceKind.qbittorrent => '',
  };

  bool get isArr =>
      this == ServiceKind.sonarr ||
      this == ServiceKind.radarr ||
      this == ServiceKind.lidarr;
}

extension ServiceConfigX on ServiceConfig {
  /// "192.168.1.10:8989" for list rows.
  String get host => baseUrl
      .replaceFirst(RegExp(r'^https?://'), '')
      .replaceFirst(RegExp(r'/$'), '');
}
