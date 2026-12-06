// Progressive enhancement: the generated matrix and its evidence links work without this file.
(() => {
  const form = document.querySelector("#coverage-filters");
  const table = document.querySelector("#coverage-table");
  if (!form || !table) return;

  const search = document.querySelector("#coverage-search");
  const language = document.querySelector("#coverage-language");
  const status = document.querySelector("#coverage-status");
  const results = document.querySelector("#coverage-results");
  const empty = document.querySelector("#coverage-empty");
  const detail = document.querySelector("#coverage-detail");
  const detailStatus = document.querySelector("#coverage-detail-status");
  const detailTitle = document.querySelector("#coverage-detail-title");
  const detailNote = document.querySelector("#coverage-detail-note");
  const detailDescription = document.querySelector("#coverage-detail-description");
  const detailRule = document.querySelector("#coverage-detail-rule");
  const detailSource = document.querySelector("#coverage-detail-source");
  const headers = [...table.querySelectorAll("thead [data-language]")];
  const rows = [...table.tBodies[0].rows];
  const labels = { covered: "Tested", untested: "Test gap", unsupported: "Unsupported", "not-applicable": "Not applicable" };
  let selected = null;

  function clearDetail() {
    console.assert(selected === null || table.contains(selected), `Selected coverage cell ${selected} must belong to the rule matrix.`);
    selected?.removeAttribute("aria-current");
    selected = null;
    detailStatus.textContent = "Rule details";
    detailTitle.textContent = "Select a cell to see the rule, its test or the reason for its gap.";
    detailNote.textContent = "Every status links back to the repository.";
    detailSource.hidden = true;
    detailDescription.hidden = true;
    detailRule.hidden = true;
    console.assert(table.querySelectorAll('[aria-current="true"]').length === 0, "Resetting coverage details must clear the selected matrix cell.");
  }

  function filter() {
    const query = search.value.trim().toLowerCase();
    const shownLanguages = headers.filter((header) => language.value === "all" || header.dataset.language === language.value);
    console.assert(shownLanguages.length > 0, `Coverage language ${language.value} must match a matrix column.`);
    for (const header of headers) header.hidden = !shownLanguages.includes(header);
    let count = 0;
    for (const row of rows) {
      let matchingStatus = false;
      for (const cell of row.querySelectorAll("td")) {
        const { language: cellLanguage, status: cellStatus } = cell.dataset;
        cell.hidden = language.value !== "all" && cellLanguage !== language.value;
        const matches = status.value === "all" || status.value === cellStatus ||
          (status.value === "gaps" && (cellStatus === "untested" || cellStatus === "unsupported"));
        if (!cell.hidden && matches) matchingStatus = true;
      }
      row.hidden = !row.dataset.rule.includes(query) || !matchingStatus;
      if (!row.hidden) count += 1;
    }
    console.assert(count <= rows.length, `Coverage filter counted ${count} matches in ${rows.length} rows.`);
    table.toggleAttribute("data-single-language", language.value !== "all");
    results.textContent = `${count} of ${rows.length} rules · ${shownLanguages.length} ${shownLanguages.length === 1 ? "language" : "languages"}`;
    empty.hidden = count !== 0;
    clearDetail();
  }

  table.addEventListener("click", (event) => {
    const link = event.target.closest(".coverage-cell");
    if (!link || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    selected?.removeAttribute("aria-current");
    selected = link;
    link.setAttribute("aria-current", "true");
    const cell = link.closest("td");
    const ruleLink = link.closest("tr").querySelector("th a");
    const header = headers.find((item) => item.dataset.language === cell.dataset.language);
    detailStatus.textContent = labels[cell.dataset.status];
    detailTitle.textContent = `${header.dataset.label} / ${link.closest("tr").dataset.rule}`;
    detailNote.textContent = link.title;
    detailDescription.textContent = ruleLink.title;
    detailDescription.hidden = false;
    detailRule.href = ruleLink.href;
    detailRule.hidden = false;
    detailSource.href = link.href;
    detailSource.textContent = cell.dataset.status === "covered" ? "View golden expectation ↗" : cell.dataset.status === "untested" ? "View test backlog ↗" : "View reason in manifest ↗";
    detailSource.hidden = false;
    detail.scrollIntoView({ block: "nearest" });
  });

  form.addEventListener("input", filter);
  form.addEventListener("submit", (event) => event.preventDefault());
  form.addEventListener("reset", () => {
    search.value = "";
    language.value = "all";
    status.value = "all";
    filter();
  });
  for (const link of document.querySelectorAll("[data-select-language]")) {
    link.addEventListener("click", () => {
      language.value = link.dataset.selectLanguage;
      filter();
    });
  }
  form.hidden = false;
  detail.hidden = false;
  filter();
})();
