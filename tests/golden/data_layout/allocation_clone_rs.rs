use std::sync::Arc;

fn copies(count: usize, text: &String, items: &Vec<u32>, handle: &Arc<u32>) {
    for _ in 0..count {
        let shared = Arc::clone(handle);
        let likewise = handle.clone();
        let owned = String::clone(text);
        let copied = Vec::clone(items);
        drop((shared, likewise, owned, copied));
    }
}
