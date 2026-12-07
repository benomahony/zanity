use crate::billing::handle as billing;
use crate::shipping::handle as shipping;
use crate::tax::handle as tax;

pub const HANDLERS: [fn() -> usize; 3] = [billing, shipping, tax];
