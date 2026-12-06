// The generated descriptions and native details remain readable without JavaScript.
(() => {
  const form = document.querySelector("#rule-filters");
  const listing = document.querySelector("#rule-list");
  if (!form || !listing) return;
  const search = document.querySelector("#rule-search");
  const severity = document.querySelector("#rule-severity");
  const results = document.querySelector("#rule-results");
  const empty = document.querySelector("#rule-empty");
  const groups = [...listing.querySelectorAll(".rule-group")];
  const entries = [...listing.querySelectorAll(".rule-entry")].map((element) => ({
    element, text: element.textContent.toLowerCase(), severity: element.dataset.severity,
  }));

  function filterRules() {
    console.assert(entries.length > 0, `The generated reference contains ${entries.length} rules; expected at least one.`);
    const query = search.value.trim().toLowerCase();
    let count = 0;
    for (const entry of entries) {
      const { element, text, severity: entrySeverity } = entry;
      const matches = text.includes(query) && (severity.value === "all" || entrySeverity === severity.value);
      element.hidden = !matches;
      if (matches) count += 1;
    }
    console.assert(count <= entries.length, `Rule filtering counted ${count} matches in ${entries.length} entries.`);
    for (const group of groups) group.hidden = !group.querySelector(".rule-entry:not([hidden])");
    results.textContent = `${count} of ${entries.length} rules`;
    empty.hidden = count !== 0;
  }

  function openLinkedRule() {
    const target = document.getElementById(location.hash.slice(1));
    if (!(target instanceof HTMLDetailsElement)) return;
    console.assert(listing.contains(target), `Linked rule ${target.id} must be inside the rule reference.`);
    console.assert(target.querySelector(".rule-description"), `Linked rule ${target.id} must have a generated description.`);
    if (target.hidden) {
      form.reset();
    }
    target.open = true;
    target.scrollIntoView({ block: "start" });
  }

  form.addEventListener("input", filterRules);
  form.addEventListener("submit", (event) => event.preventDefault());
  form.addEventListener("reset", () => {
    search.value = "";
    severity.value = "all";
    filterRules();
  });
  window.addEventListener("hashchange", openLinkedRule);
  form.hidden = false;
  filterRules();
  openLinkedRule();
})();
