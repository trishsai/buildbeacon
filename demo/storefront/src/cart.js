/* cart view */
import { money } from './money.js';
export function cart(items) {
  return items.map((item) => `<li>${item.name} ${money(item.cents)}</li>`).join('');
}
