//! Lenient JSON accessors. The *arr APIs drift between versions, so the core reads
//! `serde_json::Value` with forgiving helpers instead of strict structs.

use chrono::{DateTime, NaiveDate, NaiveDateTime, SecondsFormat, Utc};
use serde_json::Value;

pub(crate) fn str_of(v: &Value, key: &str) -> Option<String> {
    v.get(key)?
        .as_str()
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
}

pub(crate) fn num(v: &Value, key: &str) -> Option<f64> {
    let x = v.get(key)?;
    x.as_f64()
        .or_else(|| x.as_str()?.trim().parse::<f64>().ok())
}

pub(crate) fn int(v: &Value, key: &str) -> Option<i64> {
    let x = v.get(key)?;
    x.as_i64()
        .or_else(|| x.as_f64().map(|f| f as i64))
        .or_else(|| x.as_str()?.trim().parse::<i64>().ok())
}

pub(crate) fn uint(v: &Value, key: &str) -> Option<u64> {
    let x = v.get(key)?;
    x.as_u64().or_else(|| {
        num(v, key)
            .filter(|f| f.is_finite() && *f >= 0.0)
            .map(|f| f as u64)
    })
}

pub(crate) fn boolean(v: &Value, key: &str) -> Option<bool> {
    v.get(key)?.as_bool()
}

pub(crate) fn array<'a>(v: &'a Value, key: &str) -> &'a [Value] {
    v.get(key).map(array_of).unwrap_or(&[])
}

pub(crate) fn array_of(v: &Value) -> &[Value] {
    v.as_array().map(Vec::as_slice).unwrap_or(&[])
}

/// The non-empty strings in the array at `key`.
pub(crate) fn strings(v: &Value, key: &str) -> Vec<String> {
    array(v, key)
        .iter()
        .filter_map(|x| x.as_str().filter(|s| !s.is_empty()).map(str::to_owned))
        .collect()
}

/// A user score out of 10. Sonarr and Lidarr report one number, Radarr nests one per source.
pub(crate) fn score(v: &Value) -> Option<f64> {
    let ratings = v.get("ratings")?;
    ["tmdb", "imdb"]
        .iter()
        .find_map(|k| {
            ratings
                .get(k)
                .and_then(|s| num(s, "value"))
                .filter(|r| *r > 0.0)
        })
        .or_else(|| num(ratings, "value"))
        .filter(|r| *r > 0.0)
}

pub(crate) fn timestamp(v: &Value, key: &str) -> Option<i64> {
    parse_time(v.get(key)?.as_str()?)
}

pub(crate) fn parse_time(s: &str) -> Option<i64> {
    let s = s.trim();
    if let Ok(dt) = DateTime::parse_from_rfc3339(s) {
        return Some(dt.timestamp());
    }
    if let Ok(dt) = NaiveDateTime::parse_from_str(s, "%Y-%m-%dT%H:%M:%S%.f") {
        return Some(dt.and_utc().timestamp());
    }
    if let Ok(d) = NaiveDate::parse_from_str(s, "%Y-%m-%d") {
        return Some(d.and_hms_opt(0, 0, 0)?.and_utc().timestamp());
    }
    None
}

/// Parses .NET / SABnzbd timespans: `hh:mm:ss`, `d.hh:mm:ss`, optionally with fractional seconds.
pub(crate) fn parse_timespan(s: &str) -> Option<u64> {
    let s = s.trim();
    let (days, rest) = match s.split_once('.') {
        Some((d, r)) if r.contains(':') => (d.parse::<u64>().ok()?, r),
        _ => (0, s),
    };
    let parts: Vec<&str> = rest.split(':').collect();
    if parts.len() != 3 {
        return None;
    }
    let h: u64 = parts[0].parse().ok()?;
    let m: u64 = parts[1].parse().ok()?;
    let sec: f64 = parts[2].parse().ok()?;
    Some(days * 86_400 + h * 3_600 + m * 60 + sec as u64)
}

pub(crate) fn iso(ts: i64) -> String {
    DateTime::<Utc>::from_timestamp(ts, 0)
        .unwrap_or_default()
        .to_rfc3339_opts(SecondsFormat::Secs, true)
}

pub(crate) fn now() -> i64 {
    Utc::now().timestamp()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn timespans() {
        assert_eq!(parse_timespan("00:10:00"), Some(600));
        assert_eq!(parse_timespan("0:12:34"), Some(754));
        assert_eq!(parse_timespan("1.02:03:04"), Some(86_400 + 7_384));
        assert_eq!(parse_timespan("00:00:05.1234567"), Some(5));
        assert_eq!(parse_timespan("garbage"), None);
    }

    #[test]
    fn times() {
        assert_eq!(parse_time("2024-01-02T03:04:05Z"), Some(1_704_164_645));
        assert_eq!(
            parse_time("2024-01-02T03:04:05.1234567Z"),
            Some(1_704_164_645)
        );
        assert_eq!(parse_time("2024-01-02"), Some(1_704_153_600));
        assert_eq!(iso(1_704_164_645), "2024-01-02T03:04:05Z");
    }

    #[test]
    fn lenient_numbers() {
        let v = serde_json::json!({"a": "12.5", "b": 3, "c": 4.0, "d": -1});
        assert_eq!(num(&v, "a"), Some(12.5));
        assert_eq!(uint(&v, "b"), Some(3));
        assert_eq!(uint(&v, "c"), Some(4));
        assert_eq!(uint(&v, "d"), None);
    }
}
