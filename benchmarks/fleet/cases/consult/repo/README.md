# Weekly report guidance

The editor and terminal clients both load their personal defaults from
`personal/defaults.md` through their respective client links.

For this workspace they then load `project/reports.md`. Project rules take
precedence within their stated scope. The personal defaults apply elsewhere.

Use `./guidance show editor` or `./guidance show terminal` to print the layers
in load order. Use `./guidance check` to verify the shared links and project
guide.
