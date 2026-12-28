# Copied from Sonora

Lumina keeps its own copies of Sonora's code (user's decision, 2026-12-10: Sonora stays
untouched; no shared frameworks). Copied from Sonora at commit f60bd1f:

| Lumina | Sonora original | Changes |
|--------|-----------------|---------|
| PlexKit/ | sonora/PlexKit/ | + videoSections (movie/show/photo libraries); PKAuth setShortCode: (4-character code for plex.tv/link) |
| Shared/LMSession.{h,m} | sonora/Shared/SNSession.{h,m} | renamed; product "Lumina"; a server counts if it has video libraries |
| Shared/LMArt.{h,m} | sonora/Shared/SNArt.{h,m} | renamed |
| Star/main.m | sonora/Star/main.m | log in ~/Library/Logs/Lumina, /Users/Shared/Lumina-handtest |

A fix in one copy may be needed in the other: compare with `git diff f60bd1f -- sonora/<file>`.
