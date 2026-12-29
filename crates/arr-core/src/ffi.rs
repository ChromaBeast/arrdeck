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

    pub async fn retry_import(&self, item: QueueItem) -> Result<(), ArrError> {
        self.deck.retry_import(&item).await
    }

    pub async fn calendar(&self, start: i64, end: i64, unmonitored: bool) -> CalendarResponse {
        self.deck.calendar_with(start, end, unmonitored).await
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

    pub async fn indexers(&self) -> IndexersResponse {
        self.deck.indexers().await
    }

    pub async fn set_indexer_enabled(
        &self,
        indexer: Indexer,
        enabled: bool,
    ) -> Result<(), ArrError> {
        self.deck.set_indexer_enabled(&indexer, enabled).await
    }

    pub async fn test_indexers(&self, service_id: String) -> Result<Vec<IndexerTest>, ArrError> {
        self.deck.test_indexers(&service_id).await
    }

    pub async fn indexer_search(
        &self,
        service_id: String,
        term: String,
        categories: Vec<i32>,
        offset: u32,
    ) -> Result<Vec<Release>, ArrError> {
        self.deck
            .indexer_search(&service_id, &term, &categories, offset)
            .await
    }

    pub async fn grab(&self, release: Release) -> Result<(), ArrError> {
        self.deck.grab(&release).await
    }

    pub async fn requests(&self, take: u32) -> RequestsResponse {
        self.deck.requests(take).await
    }

    pub async fn approve_request(&self, request: MediaRequest) -> Result<(), ArrError> {
        self.deck.approve_request(&request).await
    }

    pub async fn decline_request(&self, request: MediaRequest) -> Result<(), ArrError> {
        self.deck.decline_request(&request).await
    }

    pub async fn delete_request(&self, request: MediaRequest) -> Result<(), ArrError> {
        self.deck.delete_request(&request).await
    }

    pub async fn discover(
        &self,
        service_id: String,
        term: String,
        ratings: bool,
    ) -> Result<Vec<DiscoverItem>, ArrError> {
        self.deck.discover(&service_id, &term, ratings).await
    }

    pub async fn request_options(&self, service_id: String) -> Result<RequestOptions, ArrError> {
        self.deck.request_options(&service_id).await
    }

    pub async fn request_media(
        &self,
        item: DiscoverItem,
        seasons: Option<String>,
        is_4k: bool,
    ) -> Result<(), ArrError> {
        self.deck
            .request_media(&item, seasons.as_deref(), is_4k)
            .await
    }

    pub async fn discover_home(&self, ratings: bool) -> DiscoverResponse {
        self.deck.discover_home(ratings).await
    }

    pub async fn discover_more(
        &self,
        service_id: String,
        row_id: String,
        page: u32,
        ratings: bool,
    ) -> Result<Vec<DiscoverTitle>, ArrError> {
        self.deck
            .discover_more(&service_id, &row_id, page, ratings)
            .await
    }

    pub async fn discover_browse(
        &self,
        service_id: String,
        query: DiscoverQuery,
        page: u32,
        ratings: bool,
    ) -> Result<Vec<DiscoverTitle>, ArrError> {
        self.deck
            .discover_browse(&service_id, &query, page, ratings)
            .await
    }

    pub async fn jellyfin_library(&self, series: bool) -> JellyfinLibrary {
        self.deck.jellyfin_library(series).await
    }

    pub async fn wanted(&self, cutoff: bool) -> WantedResponse {
        self.deck.wanted(cutoff).await
    }

    pub async fn discover_lookup(
        &self,
        service_id: String,
        title: DiscoverTitle,
    ) -> Result<SearchResult, ArrError> {
        self.deck.discover_lookup(&service_id, &title).await
    }

    pub async fn activity(&self, since: i64) -> ActivityResponse {
        self.deck.activity(since).await
    }

    /// Probes home-then-remote addresses and switches each service to the one that answers.
    pub async fn resolve_addresses(&self) -> Vec<ActiveAddress> {
        self.deck.resolve_addresses().await
    }
}

/// Validates a service before the user saves it.
#[uniffi::export(async_runtime = "tokio")]
pub async fn test_connection(config: ServiceConfig) -> Result<ServiceInfo, ArrError> {
    ArrDeck::test_connection(config).await
}
