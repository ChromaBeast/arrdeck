/// Errors surfaced to the apps. Messages are written to be shown to the user as-is.
#[derive(Debug, Clone, PartialEq, thiserror::Error)]
#[cfg_attr(feature = "ffi", derive(uniffi::Error))]
pub enum ArrError {
    #[error("Couldn't reach {service}: {message}")]
    Network { service: String, message: String },

    #[error("{service} rejected the credentials. Check the API key or username and password.")]
    Auth { service: String },

    #[error("{service} returned HTTP {status}: {message}")]
    Http {
        service: String,
        status: u16,
        message: String,
    },

    #[error("{service} sent a response ArrDeck didn't understand: {message}")]
    Parse { service: String, message: String },

    #[error("{message}")]
    Config { message: String },

    #[error("{message}")]
    Unsupported { message: String },

    #[error("{message}")]
    NotFound { message: String },
}

impl ArrError {
    pub(crate) fn config(message: impl Into<String>) -> Self {
        Self::Config {
            message: message.into(),
        }
    }

    pub(crate) fn unsupported(message: impl Into<String>) -> Self {
        Self::Unsupported {
            message: message.into(),
        }
    }
}
