export const categories = ['coding', 'communication', 'browsing', 'other'] as const;
export type Category = (typeof categories)[number];

/** The Mac's colors, checked there for contrast and color blindness on light and dark. */
export const categoryColor: Record<Category, string> = {
  coding: '#338CED',
  communication: '#E76624',
  browsing: '#00A888',
  other: '#8E8E93',
};

export const categoryName = (category: Category) => category[0].toUpperCase() + category.slice(1);

export const isCategory = (value: unknown): value is Category => categories.includes(value as Category);
