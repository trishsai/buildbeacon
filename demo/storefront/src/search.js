/* search view */
import { money } from './money.js';
export function search(items) {
  return items.map((item) => `<li>${item.name} ${money(item.cents)}</li>`).join('');
}
