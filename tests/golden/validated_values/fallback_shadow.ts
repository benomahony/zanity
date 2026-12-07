function number(Number: { parseInt(s: string, radix: number): number }, text: string): number {
  return Number.parseInt(text, 10) || 1;
}
