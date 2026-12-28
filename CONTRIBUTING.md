# Contributing

Bug reports, small fixes and ideas are welcome. English or German, both work.

## Report a bug

[Open an issue](https://github.com/emir55-alt/Heft/issues/new/choose). The most useful thing you can add is a short Markdown sample that breaks Heft. Please don't paste private notes.

## Change something

1. For anything bigger than a small fix, open an issue first. It saves you from building something that won't be merged.
2. Build it as described in the [README](README.md#build-it-yourself). `HEFT_NICHT_INSTALLIEREN=1` keeps your installed copy untouched.
3. Run the tests that touch your change. The app tests use a throwaway folder, never your notes.

   ```sh
   cd app/kern && cargo test                                    # the Rust core
   cd .. && zsh test-lauf.sh slash                              # one mode of the app
   ```

4. Open a pull request that does one thing. A screenshot helps if something looks different.

## Good to know about the code

- File names, functions and comments are German. New code can be English, nobody will translate you.
- `app/quelle/` is the interface (Swift), `app/kern/` the core (Rust). Everything that reads or typesets Markdown belongs in the core.
- Plain files come first. A feature that needs a database, an account or a network connection won't be merged.
- Animations are springs, can be interrupted and respect Reduce Motion. See `app/quelle/Bewegung.swift`.
