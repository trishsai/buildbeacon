/* checkout view */
import { money } from './money.js';
export function checkout(items) {
  return items.map((item) => `<li>${item.name} ${money(item.cents)}</li>`).join('');
}
