//! UniFFI surface for the Swift (iOS/macOS) and Kotlin (Android) apps.
//! Async methods become `async` in Swift and `suspend` in Kotlin.

use crate::{deck::ArrDeck, error::ArrError, model::*};
use std::sync::Arc;

#[derive(uniffi::Object)]
pub struct ArrDeckClient {
    deck: ArrDeck,
}

#[uniffi::export(async_runtime = "tokio")]
impl ArrDeckClient {
    #[uniffi::constructor]
    pub fn new() -> Arc<Self> {
        Arc::new(Self {
            deck: ArrDeck::new(),
        })
    }

    pub fn set_services(&self, services: Vec<ServiceConfig>) -> Result<(), ArrError> {
        self.deck.set_services(services)
    }

    pub fn services(&self) -> Vec<ServiceConfig> {
        self.deck.services()
    }

    pub async fn dashboard(&self) -> DashboardResponse {
        self.deck.dashboard().await
    }

    pub async fn library(&self, kind: Option<MediaKind>) -> LibraryResponse {
        self.deck.library(kind).await
    }

    pub async fn search_missing(&self, item: MediaItem) -> Result<(), ArrError> {
        self.deck.search_missing(&item).await
    }

    pub async fn queue(&self, include_completed: bool) -> QueueResponse {
        self.deck.queue(include_completed).await
    }

    pub async fn pause(&self, item: QueueItem) -> Result<(), ArrError> {
        self.deck.pause(&item).await
    }

    pub async fn resume(&self, item: QueueItem) -> Result<(), ArrError> {
        self.deck.resume(&item).await
    }

    pub async fn remove(
        &self,
        item: QueueItem,
        delete_files: bool,
        blocklist: bool,
    ) -> Result<(), ArrError> {
        self.deck.remove(&item, delete_files, blocklist).await
    }

    pub async fn calendar(&self, start: i64, end: i64) -> CalendarResponse {
        self.deck.calendar(start, end).await
    }

    pub async fn search(
        &self,
        service_id: String,
        term: String,
    ) -> Result<Vec<SearchResult>, ArrError> {
        self.deck.search(&service_id, &term).await
    }

    pub async fn add_context(&self, service_id: String) -> Result<AddContext, ArrError> {
        self.deck.add_context(&service_id).await
    }

    pub async fn add(
        &self,
        result: SearchResult,
        request: AddRequest,
    ) -> Result<MediaItem, ArrError> {
        self.deck.add(&result, &request).await
    }
}

/// Validates a service before the user saves it.
#[uniffi::export(async_runtime = "tokio")]
pub async fn test_connection(config: ServiceConfig) -> Result<ServiceInfo, ArrError> {
    ArrDeck::test_connection(config).await
}
