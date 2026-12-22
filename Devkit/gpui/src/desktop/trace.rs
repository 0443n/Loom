use log::{LevelFilter, Log, Metadata, Record};

struct Trace;

impl Log for Trace {
    fn enabled(&self, metadata: &Metadata<'_>) -> bool {
        metadata.target().starts_with("gpui_platform_windows")
    }

    fn log(&self, record: &Record<'_>) {
        if self.enabled(record.metadata()) {
            eprintln!("LoomDesktop: {}", record.args());
        }
    }

    fn flush(&self) {}
}

pub fn install() {
    if std::env::var_os("LOOM_HOST_TRACE").is_some() && log::set_logger(&Trace).is_ok() {
        log::set_max_level(LevelFilter::Trace);
    }
}
