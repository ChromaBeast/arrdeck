//! ArrDeck core.
//!
//! One async API over Sonarr, Radarr, Lidarr, Prowlarr, qBittorrent, SABnzbd, Jellyfin and Jellyseerr:
//!
//! * [`ArrDeck::library`]: TV, movies and music from every *arr service, merged.
//! * [`ArrDeck::queue`]: every download, with download-client rows matched to the
//!   *arr record that grabbed them (so a torrent shows as "Severance S02E03", not a release name).
//! * [`ArrDeck::calendar`]: upcoming episodes, movie releases and albums.
//! * [`ArrDeck::dashboard`]: queue summary, upcoming releases and Jellyfin "now playing".
//!
//! A failing service never fails the whole call: aggregate responses carry the
//! successful items plus a list of [`ServiceFailure`]s for the UI to show.
//!
//! With the `ffi` feature the same API is exported through UniFFI for Swift and Kotlin.

mod arr;
mod deck;
mod error;
mod http;
mod jellyfin;
mod json;
mod model;
mod prowlarr;
mod qbit;
mod sab;
mod seerr;
mod tvmaze;

#[cfg(feature = "ffi")]
mod ffi;

pub use deck::ArrDeck;
pub use error::ArrError;
pub use model::*;

#[cfg(feature = "ffi")]
uniffi::setup_scaffolding!();
