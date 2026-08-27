/**
 * i18n.js — Sistema de internacionalización
 * Carga traducciones desde archivos JSON y provee t() para acceso por clave.
 * Requisito del assessment: "disponible en español e inglés, evitar cadenas incrustadas"
 */
const I18n = (() => {
  let _lang = localStorage.getItem('rw_lang') || 'en';
  let _translations = {};

  async function load(lang) {
    _lang = lang;
    localStorage.setItem('rw_lang', lang);
    try {
      const res = await fetch(`/i18n/${lang}.json?v=${Date.now()}`);
      _translations = await res.json();
    } catch (e) {
      console.error('Error cargando traducciones:', e);
    }
  }

  /** Accede a una clave anidada: t('login.title') → "Riwi — Plataforma..." */
  function t(key) {
    const keys = key.split('.');
    let val = _translations;
    for (const k of keys) {
      val = val?.[k];
    }
    return val || key;
  }

  function currentLang() { return _lang; }

  /** Aplica traducciones a todos los elementos con data-i18n */
  function applyToDOM() {
    document.querySelectorAll('[data-i18n]').forEach(el => {
      const key = el.getAttribute('data-i18n');
      const translation = t(key);
      if (el.tagName === 'INPUT' || el.tagName === 'TEXTAREA') {
        el.placeholder = translation;
      } else {
        el.textContent = translation;
      }
    });
  }

  return { load, t, currentLang, applyToDOM };
})();
