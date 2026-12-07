enum Failure { Read, Wrapped(std::io::Error) }

fn loses() -> Result<Vec<u8>, Failure> {
    std::fs::read("records").map_err(|_| Failure::Read)
}

fn preserves() -> Result<Vec<u8>, Failure> {
    std::fs::read("records").map_err(|cause| Failure::Wrapped(cause))
}
