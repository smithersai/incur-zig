# Changelog

## Unreleased

- Choose `.json` or `.jsonl` on `renderAlloc`. The default remains TOON.
- Apply token windows to the final formatted text in each mode. JSON
  values use JavaScript numeric and property ordering conventions.

## 0.1.0

First version of the Incur output module. Format JSON values as TOON, estimate
the original token count and render UTF-8 windows with continuation metadata.
The npm CLI remains the reference for behavior.
