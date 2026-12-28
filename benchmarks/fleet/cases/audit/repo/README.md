# Shelf labels

The packing station prints shelf labels in the form `SKU<TAB>SHELF`. Both the
initial print command and the replacement hook take a SKU followed by a shelf
code and return one line in this format.

```sh
bin/print-label T184 B-14
hooks/reprint-label T184 B-14
```

The release includes the label commands, shell library, and their tests and
test data. The local `snapshot` utility lists release files and displays their
contents. Run `./snapshot` to open the release index.

Run the existing checks from the checkout with `./tests/print_test.bash` and
`./tests/reprint_test.bash`.
