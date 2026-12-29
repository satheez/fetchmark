# Site icons

Fetchmark shows the icon of the site a link comes from. **No site's logo is kept in this repository or in the apps.** Logos are trademarks, and some owners, YouTube among them, ask for approval before anyone uses theirs. So the apps do what a browser does for a tab: load the icon the site itself offers, and show it beside that site's link.

How both apps do it:

1. **When:** only once a link is looked up. For the sites in `sites.json`, as the lookup starts; for any other site, after yt-dlp has read the link. Never while typing, and never for the list on the Download page, so Fetchmark still talks only to sites you use. With a proxy set, no icon is loaded, because the request wouldn't go through it.
2. **Where from:** the site's main page over https. `<link rel="icon">` and `apple-touch-icon` say where the icons are: the smallest one of at least 64 pixels wins, else the largest. SVG icons are skipped. If there's none, `/favicon.ico`.
3. **Kept:** in the app's own folder, under `icons/`, for 30 days.
4. **No icon:** the plain symbol stays, or just the site's name.

`tests/icon-cases.json` holds pages with the icon each app must pick.
