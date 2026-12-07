const active = new Set<string>();
declare function subscribe(fn: (id: string) => void): void;

function tracker() {
    subscribe((id) => { active.add(id); });
}

function stop(id: string) { active.delete(id); }

function shadowed() {
    const active = new Set<string>();
    subscribe((id) => { active.add(id); });
}
