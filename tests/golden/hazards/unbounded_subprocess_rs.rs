fn status() -> std::io::Result<std::process::ExitStatus> {
    ::std::process::Command::new("true").status()
}

fn output() -> std::io::Result<std::process::Output> {
    ::std::process::Command::new("true").output()
}

fn start() -> std::io::Result<std::process::Child> {
    ::std::process::Command::new("true").spawn()
}

fn other() {
    extension::Command::new("true").output();
}

mod extension {
    pub struct Command;

    impl Command {
        pub fn new(_program: &str) -> Self { Self }
        pub fn output(&self) -> usize { 0 }
    }
}
