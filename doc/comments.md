# Comment markers

Put a marker directly after the language's comment leader (`#`, `//`, `--`),
then a space: `#+ text`, `//+ text`, `--+ text`. Choose it by meaning. This
applies to every language in the repo, including the Makefile.

`tagdefs` in `rx-louder/tl/rx_louder/init.tl` defines and highlights the
markers. If you change them there, update this table too.

| Marker | Meaning |
|---|---|
| `=` | Title, like an H1. Short titles only, **never prose** |
| `-` | Notice, warning or gotcha; or a sub-heading |
| `+` | FYI: explanation or rationale. Use this for ordinary prose |
| `?` | Question or explanatory note, e.g. why an include is needed |
| `!` | Attention: important, must not be broken |
| `@` | Reference or link |
| `&` | Staged or example code and commands, including commented-out code |
| `<` | Input or upstream |
| `>` | Output or downstream |
| `$` | Cost, performance or memory |
| `O` | Big-O complexity |
| `~` | Deprecated, to be removed |
| `/` | Documentation |
| `\|` | Restrictions, ranges or validations |

For a block, use an optional title, then `+` lines. Use other markers only
on the lines they fit:

```make
#= Fail Fast
#+ Abort a recipe line on the first failing command.
#- Not covered: failures inside $(shell ...).
#! Always pass LUAROCKS_FLAGS.
#@ https://example.com/reference
```

Some older comments still use `=` for prose. Don't copy that style.
