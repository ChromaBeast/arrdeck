use anyhow::{Context, Result};
use arr_core::*;
use chrono::{DateTime, Local, Utc};
use clap::{Parser, Subcommand, ValueEnum};
use serde::{Deserialize, Serialize};
use std::path::PathBuf;

#[derive(Deserialize)]
struct ConfigFile {
    services: Vec<ServiceConfig>,
}

/// ArrDeck dev CLI: runs the shared Rust core against your real servers.
#[derive(Parser)]
#[command(name = "arrdeck", version)]
struct Cli {
    /// Service config file (see arrdeck.example.json)
    #[arg(short, long, default_value = "arrdeck.json", global = true)]
    config: PathBuf,
    /// Print raw JSON instead of a table
    #[arg(long, global = true)]
    json: bool,
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    /// Check every service and print its version
    Test,
    /// Queue summary, upcoming releases and Jellyfin now playing
    Dashboard,
    /// TV, movies and music across all *arrs
    Library {
        #[arg(long)]
        kind: Option<Kind>,
    },
    /// Unified download queue
    Queue {
        /// Also show seeding / finished downloads no *arr is tracking
        #[arg(long)]
        all: bool,
    },
    /// Upcoming releases
    Calendar {
        #[arg(long, default_value_t = 7)]
        days: i64,
    },
    /// Look up new titles in one *arr service
    Search {
        service: String,
        #[arg(required = true, num_args = 1..)]
        term: Vec<String>,
    },
    /// Pause a queue item (id from `arrdeck queue`)
    Pause { id: String },
    /// Resume a queue item
    Resume { id: String },
    /// Remove a queue item
    Remove {
        id: String,
        /// Delete downloaded data (download-client-only items)
        #[arg(long)]
        delete_files: bool,
        /// Blocklist the release so the *arr doesn't grab it again
        #[arg(long)]
        blocklist: bool,
    },
    /// Prowlarr indexers with health and stats
    Indexers {
        /// Also test every indexer
        #[arg(long)]
        test: bool,
    },
    /// Jellyseerr requests
    Requests,
    /// Grabs, imports and failures in the last N hours (what notifications are built from)
    Activity {
        #[arg(long, default_value_t = 24)]
        hours: i64,
    },
}

#[derive(Clone, Copy, ValueEnum)]
enum Kind {
    Series,
    Movie,
    Artist,
}

impl From<Kind> for MediaKind {
    fn from(k: Kind) -> Self {
        match k {
            Kind::Series => MediaKind::Series,
            Kind::Movie => MediaKind::Movie,
            Kind::Artist => MediaKind::Artist,
        }
    }
}

#[tokio::main]
async fn main() -> Result<()> {
    let cli = Cli::parse();
    let raw = std::fs::read_to_string(&cli.config).with_context(|| {
        format!(
            "reading {} (copy arrdeck.example.json to get started)",
            cli.config.display()
        )
    })?;
    let cfg: ConfigFile = serde_json::from_str(&raw).context("parsing the config file")?;
    let deck = ArrDeck::new();
    deck.set_services(cfg.services.clone())?;
    // Home address first, remote (e.g. Tailscale) if home doesn't answer.
    deck.resolve_addresses().await;

    match cli.command {
        Command::Test => {
            for c in cfg.services {
                let label = format!("{} ({})", c.name, c.kind.label());
                match ArrDeck::test_connection(c).await {
                    Ok(info) => println!("✓ {label}  v{}  ({:?})", info.version, info.address),
                    Err(e) => println!("✗ {label}  {e}"),
                }
            }
        }
        Command::Dashboard => {
            let d = deck.dashboard().await;
            if cli.json {
                return print_json(&d);
            }
            println!(
                "Downloads: {} active, {} waiting, {}/s",
                d.active_downloads,
                d.waiting_downloads,
                bytes(d.total_speed_bps)
            );
            if let Some(s) = &d.stats {
                println!(
                    "Jellyfin: {} movies, {} series ({} episodes), {} artists, {} albums",
                    s.movies, s.series, s.episodes, s.artists, s.albums
                );
            }
            if !d.now_playing.is_empty() {
                println!("\nNow playing");
                for p in &d.now_playing {
                    println!(
                        "  {} on {}: {}{}  [{}{}]",
                        p.user,
                        p.device,
                        p.title,
                        p.subtitle
                            .as_deref()
                            .map(|s| format!(" · {s}"))
                            .unwrap_or_default(),
                        duration(p.position_secs),
                        if p.paused { ", paused" } else { "" }
                    );
                }
            }
            println!("\nComing up");
            for e in &d.upcoming {
                println!(
                    "  {}  {} · {}{}",
                    date(e.air_date),
                    e.title,
                    e.subtitle,
                    if e.has_file { "  ✓" } else { "" }
                );
            }
            print_errors(&d.errors);
        }
        Command::Library { kind } => {
            let lib = deck.library(kind.map(Into::into)).await;
            if cli.json {
                return print_json(&lib);
            }
            for i in &lib.items {
                println!(
                    "{:<10} {:<45} {:>6} {:>4}/{:<4} {:>9}{}",
                    format!("{:?}", i.kind).to_lowercase(),
                    clip(&i.title, 45),
                    i.year.map(|y| y.to_string()).unwrap_or_default(),
                    i.have_count,
                    i.total_count,
                    bytes(i.size_on_disk),
                    if i.monitored { "" } else { "  (unmonitored)" }
                );
            }
            println!("\n{} items", lib.items.len());
            print_errors(&lib.errors);
        }
        Command::Queue { all } => {
            let q = deck.queue(all).await;
            if cli.json {
                return print_json(&q);
            }
            for i in &q.items {
                println!(
                    "{:<11} {:>5.1}%  {:<40} {:<28} {:>9}/s  eta {:<8} {}",
                    format!("{:?}", i.status).to_lowercase(),
                    i.progress * 100.0,
                    clip(&i.title, 40),
                    clip(i.subtitle.as_deref().unwrap_or(""), 28),
                    bytes(i.speed_bps.unwrap_or(0)),
                    i.eta_seconds.map(duration).unwrap_or_else(|| "-".into()),
                    i.id
                );
                if let Some(m) = &i.message {
                    println!("            ↳ {m}");
                }
            }
            println!(
                "\n{} items, {}/s total",
                q.items.len(),
                bytes(q.total_speed_bps)
            );
            print_errors(&q.errors);
        }
        Command::Calendar { days } => {
            let now = Utc::now().timestamp();
            let cal = deck.calendar(now - 86_400, now + days * 86_400).await;
            if cli.json {
                return print_json(&cal);
            }
            for e in &cal.entries {
                println!(
                    "{}  {:<35} {}{}",
                    date(e.air_date),
                    clip(&e.title, 35),
                    e.subtitle,
                    if e.has_file { "  ✓" } else { "" }
                );
            }
            print_errors(&cal.errors);
        }
        Command::Search { service, term } => {
            let results = deck.search(&service, &term.join(" ")).await?;
            if cli.json {
                return print_json(&results);
            }
            for r in &results {
                println!(
                    "{:<50} {:>6}  {}{}",
                    clip(&r.title, 50),
                    r.year.map(|y| y.to_string()).unwrap_or_default(),
                    r.remote_id,
                    if r.already_added {
                        "  (in library)"
                    } else {
                        ""
                    }
                );
            }
        }
        Command::Pause { id } => {
            deck.pause(&find_queue_item(&deck, &id).await?).await?;
            println!("Paused");
        }
        Command::Resume { id } => {
            deck.resume(&find_queue_item(&deck, &id).await?).await?;
            println!("Resumed");
        }
        Command::Remove {
            id,
            delete_files,
            blocklist,
        } => {
            deck.remove(&find_queue_item(&deck, &id).await?, delete_files, blocklist)
                .await?;
            println!("Removed");
        }
        Command::Indexers { test } => {
            let res = deck.indexers().await;
            let mut tests = Vec::new();
            if test {
                for c in deck.services() {
                    if c.kind == ServiceKind::Prowlarr {
                        tests.extend(deck.test_indexers(&c.id).await?);
                    }
                }
            }
            if cli.json {
                return print_json(&(&res, &tests));
            }
            for i in &res.indexers {
                let t = tests.iter().find(|t| t.indexer_id == i.id);
                println!(
                    "{} {:<30} {:<8} {:>6} queries {:>5} grabs{}{}",
                    if i.enabled { "●" } else { "○" },
                    clip(&i.name, 30),
                    i.privacy,
                    i.queries,
                    i.grabs,
                    i.disabled_until
                        .map(|t| format!("  paused until {}", date(t)))
                        .unwrap_or_default(),
                    match t {
                        Some(t) if t.ok => "  ✓".to_string(),
                        Some(t) => format!("  ✗ {}", t.message.as_deref().unwrap_or("failed")),
                        None => String::new(),
                    }
                );
            }
            print_errors(&res.errors);
        }
        Command::Requests => {
            let res = deck.requests(200).await;
            if cli.json {
                return print_json(&res);
            }
            for r in &res.requests {
                println!(
                    "{:<10} {:<40} {:>6}  {:?}  by {}",
                    format!("{:?}", r.status),
                    clip(&r.title, 40),
                    r.year.map(|y| y.to_string()).unwrap_or_default(),
                    r.availability,
                    r.requested_by
                );
            }
            print_errors(&res.errors);
        }
        Command::Activity { hours } => {
            let res = deck.activity(Utc::now().timestamp() - hours * 3600).await;
            if cli.json {
                return print_json(&res);
            }
            for e in &res.events {
                println!(
                    "{}  {:<9} {:<35} {}",
                    date(e.at),
                    format!("{:?}", e.kind),
                    clip(&e.title, 35),
                    e.subtitle.as_deref().unwrap_or("")
                );
            }
            print_errors(&res.errors);
        }
    }
    Ok(())
}

async fn find_queue_item(deck: &ArrDeck, id: &str) -> Result<QueueItem> {
    deck.queue(true)
        .await
        .items
        .into_iter()
        .find(|i| i.id == id)
        .with_context(|| format!("no queue item '{id}'; run `arrdeck queue --all` to list ids"))
}

fn print_json<T: Serialize>(v: &T) -> Result<()> {
    println!("{}", serde_json::to_string_pretty(v)?);
    Ok(())
}

fn print_errors(errors: &[ServiceFailure]) {
    for e in errors {
        eprintln!("⚠ {}: {}", e.service_name, e.message);
    }
}

fn clip(s: &str, max: usize) -> String {
    if s.chars().count() <= max {
        s.to_string()
    } else {
        let mut out: String = s.chars().take(max.saturating_sub(1)).collect();
        out.push('…');
        out
    }
}

fn bytes(n: u64) -> String {
    const UNITS: [&str; 5] = ["B", "KB", "MB", "GB", "TB"];
    let mut v = n as f64;
    let mut u = 0;
    while v >= 1024.0 && u < UNITS.len() - 1 {
        v /= 1024.0;
        u += 1;
    }
    if u == 0 {
        format!("{n} B")
    } else {
        format!("{v:.1} {}", UNITS[u])
    }
}

fn duration(secs: u64) -> String {
    let (h, m, s) = (secs / 3600, (secs % 3600) / 60, secs % 60);
    if h > 0 {
        format!("{h}h{m:02}m")
    } else {
        format!("{m}m{s:02}s")
    }
}

fn date(ts: i64) -> String {
    DateTime::<Utc>::from_timestamp(ts, 0)
        .map(|d| d.with_timezone(&Local).format("%a %d %b %H:%M").to_string())
        .unwrap_or_default()
}
