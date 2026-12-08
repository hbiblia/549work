export type Locale = 'es' | 'en';

export const localeState = $state({ current: 'es' as Locale });

export function setLocale(locale: Locale) {
	localeState.current = locale;
	if (typeof localStorage !== 'undefined') localStorage.setItem('549work-locale', locale);
	if (typeof document !== 'undefined') document.documentElement.lang = locale;
}

export function tr(es: string, en: string) {
	return localeState.current === 'en' ? en : es;
}

export function categoryLabel(value: string) {
	const translations: Record<string, string> = {
		'Desarrollo web': 'Web development',
		'Videojuegos': 'Video games',
		'Aplicaciones': 'Applications',
		'Diseño': 'Design',
		'Programación': 'Programming',
		'Otro': 'Other',
	};
	return localeState.current === 'en' ? translations[value] ?? value : value;
}
