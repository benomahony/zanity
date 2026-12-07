static mut SEEN: [usize; 1] = [0];
static SNAPSHOT: [usize; 1] = [1];
static mut SHADOWED: [usize; 1] = [0];
const IMMUTABLE: usize = 42;

fn remember(value: usize) { unsafe { SEEN[0] = value; } }
fn reset() { unsafe { SEEN[0] = 0; } }
fn local(shadowed: &mut [usize; 1]) { shadowed[0] = 1; }
fn read() -> usize { SNAPSHOT[0] + IMMUTABLE }

use std::sync::Mutex;
static PENDING: Mutex<Vec<usize>> = Mutex::new(Vec::new());
static UNTOUCHED: Mutex<Vec<usize>> = Mutex::new(Vec::new());

fn schedule(value: usize) { PENDING.lock().unwrap().push(value); }
fn has_pending() -> bool { UNTOUCHED.lock().unwrap().is_empty() }
