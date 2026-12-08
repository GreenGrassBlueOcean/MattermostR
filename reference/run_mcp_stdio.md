# Run the MattermostR MCP Server over stdio

Starts a blocking JSON-RPC 2.0 reading loop on standard input,
dispatching Mattermost channel inspection, search, messaging, and
noise-purge tools.

## Usage

``` r
run_mcp_stdio(
  con = NULL,
  test_mode = FALSE,
  auth = NULL,
  silent = FALSE,
  out_con = stdout()
)
```

## Arguments

- con:

  Connection to read from (default: `NULL`, opening
  `file("stdin", open = "r")`).

- test_mode:

  Logical. Kept for backward compatibility; the blocking loop always
  terminates cleanly on stdin EOF (default: `FALSE`).

- auth:

  Optional `mattermost_auth` object for testing or explicit auth.

- silent:

  Logical. If `TRUE`, suppresses startup messages on
  [`stderr()`](https://rdrr.io/r/base/showConnections.html). Default
  `FALSE`.

- out_con:

  Connection to write JSON-RPC responses to (default:
  [`stdout()`](https://rdrr.io/r/base/showConnections.html), keeping OS
  fd 1 dedicated to JSON-RPC while OS fd 2 receives R and C-level
  diagnostics).

## Value

Invisibly returns `NULL` when the loop terminates.

## Details

OS file descriptor 1
([`stdout()`](https://rdrr.io/r/base/showConnections.html)) is kept
exclusively for newline-delimited JSON-RPC frames while OS file
descriptor 2 ([`stderr()`](https://rdrr.io/r/base/showConnections.html))
receives all R diagnostics, diverted tool
[`stdout()`](https://rdrr.io/r/base/showConnections.html) output, and
C-level `REprintf` messages (such as `curl.dll` SSL backend
initialization on Windows). Each request handler executes inside
`.mm_mcp_eval_isolated()` so stray
[`print()`](https://rdrr.io/r/base/print.html)/[`cat()`](https://rdrr.io/r/base/cat.html)
calls never corrupt the MCP protocol stream.

## Examples

``` r
if (FALSE) { # \dontrun{
# Production stdio mode (stdout = JSON-RPC, stderr = diagnostics)
run_mcp_stdio(silent = TRUE)
} # }
# Offline unit-test mode with in-memory connections
in_con <- textConnection('{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}', open = "r")
out_buf <- character(0)
out_con <- textConnection("out_buf", open = "w", local = TRUE)
run_mcp_stdio(con = in_con, test_mode = TRUE, silent = TRUE, out_con = out_con)
close(in_con); close(out_con)
```
