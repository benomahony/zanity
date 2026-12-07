fn copies(count: usize, text: &String, items: &Vec<u8>, shared: &::std::sync::Arc<u8>) {
    for _ in 0..count {
        let retain = shared.clone();
        let retain_qualified = ::std::sync::Arc::clone(shared);
        let bytes = items.clone();
        let owned = text.clone();
        let explicit_bytes = Vec::clone(items);
        let explicit_text = String::clone(text);
        drop((retain, retain_qualified, bytes, owned, explicit_bytes, explicit_text));
    }
}

fn local_shadow(count: usize, shared: &::std::sync::Arc<u8>, items: &Vec<u8>) {
    for _ in 0..count {
        let retain = shared.clone();
        {
            let shared = items;
            let bytes = shared.clone();
            drop(bytes);
        }
        let retain_again = shared.clone();
        drop((retain, retain_again));
    }
}

fn local_annotation(count: usize, original: &::std::rc::Rc<u8>) {
    let shared: &::std::rc::Rc<u8> = original;
    for _ in 0..count {
        let retain = shared.clone();
        drop(retain);
    }
}
