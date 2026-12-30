function reported(element: HTMLElement, note: string, title?: string) {
  element.innerHTML = note;
  element.innerHTML = `<p>${title}</p>`;
  element.insertAdjacentHTML("beforeend", "<p>" + note);
  document.writeln(note);
  return { dangerouslySetInnerHTML: { __html: note } };
}

function fixed(element: HTMLElement, note: string, count: number, open: boolean) {
  element.innerHTML = `<p>${count}</p>`;
  element.innerHTML = "<p>" + open + "</p>";
  element.innerHTML = DOMPurify.sanitize(note);
  element.textContent = note;
}
