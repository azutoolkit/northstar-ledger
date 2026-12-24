export const THEME_KEY = "northstar:theme";
export const THEME_CHANGED = "northstar:theme-changed";

/** Runs in the document head, before the first paint, so the page never flashes the wrong theme. */
export const themeScript = `(()=>{const d=matchMedia("(prefers-color-scheme: dark)");const a=()=>{let t=null;try{t=localStorage.getItem("${THEME_KEY}")}catch{}
document.documentElement.dataset.theme=t==="light"||t==="dark"?t:d.matches?"dark":"light"};a();d.addEventListener("change",a);addEventListener("${THEME_CHANGED}",a)})()`;
