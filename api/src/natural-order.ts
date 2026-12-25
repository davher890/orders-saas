/** Sorts names as people do: "Terraza 2" goes before "Terraza 10". */
export const naturalOrder = new Intl.Collator('es', { numeric: true }).compare
