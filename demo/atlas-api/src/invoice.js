export function lineTotal({ cents, quantity }) {
  return cents * quantity;
}

export function invoiceTotal(lines, taxRate = 0) {
  const subtotal = lines.reduce((sum, line) => sum + lineTotal(line), 0);
  return Math.floor(subtotal * (1 + taxRate));
}
