// Which figures a page shows. One set of files (console.js, stage.js, film.js, live.js) serves every page; a page's
// main.js names its figures here before it loads them: the Theater's cast (theater.js), or the Hatchery's spider and
// egg (hatchery/open.js). label: what the row of buttons that picks between them is called.
export const PAGE = {cast: null, label: 'THE CAST'};
export const open = (cast, more = {}) => Object.assign(PAGE, {cast}, more);
