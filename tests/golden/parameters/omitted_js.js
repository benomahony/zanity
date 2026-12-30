function sized({ width, height }, seed = 1) {
  const area = width * height;
  const doubled = area * 2;
  return doubled;
}

sized({ width: 1, height: 2 });
