function reported(element, note, title) {
  element.innerHTML = note;
  element.outerHTML = `<p>${note}</p>`;
  element.innerHTML += "<li>" + note + "</li>";
  element.innerHTML = "<h1>" + title + "</h1><p>" + `${note}</p>`;
  element.innerHTML = note || "";
  element.insertAdjacentHTML("beforeend", note);
  document.write(note);
  document.createRange().createContextualFragment(note);
  return { dangerouslySetInnerHTML: { __html: note } };
}

const listed = (list, notes) => {
  notes.forEach((entry) => {
    list.innerHTML += `<li>${entry}</li>`;
  });
};

function fixed(element, note, stream) {
  element.textContent = note;
  element.innerHTML = "<p>Ready</p>";
  element.innerHTML = DOMPurify.sanitize(note);
  element.innerHTML = `<p>${escapeHtml(note)}</p>`;
  element.innerHTML = "<p>" + escapeHtml(note) + "</p>";
  const escaped = escapeHtml(note);
  element.innerHTML = escaped;
  element.insertAdjacentText("beforeend", note);
  stream.write(note);
  return { dangerouslySetInnerHTML: { __html: DOMPurify.sanitize(note) } };
}
