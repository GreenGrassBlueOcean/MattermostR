library(testthat)

test_that("run_mcp_stdio defaults out_con to stdout() and isolates tool stdout into stderr", {
  expect_identical(deparse(formals(run_mcp_stdio)$out_con), "stdout()")

  mock_auth <- structure(
    list(base_url = "https://mock.mattermost.com", headers = "Bearer mock_token"),
    class = "mattermost_auth"
  )

  reqs <- c(
    '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}',
    '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"mm_list_channels","arguments":{}}}'
  )
  in_con <- textConnection(reqs, open = "r")
  out_text <- character(0)
  out_con <- textConnection("out_text", open = "w", local = TRUE)
  on.exit({
    try(close(in_con), silent = TRUE)
    try(close(out_con), silent = TRUE)
  }, add = TRUE)

  # Simulate noisy tool handler that writes stray stdout via cat()/print()
  mockery::stub(run_mcp_stdio, ".mm_mcp_handle_request", function(req, state) {
    if (identical(req$method, "tools/call")) {
      cat("STRAY_STDOUT_NOISE_MUST_NOT_LEAK\n")
      print("MORE_NOISE")
      return(list(jsonrpc = "2.0", id = req$id, result = list(isError = FALSE)))
    }
    list(jsonrpc = "2.0", id = req$id, result = list(serverInfo = list(name = "mattermost-ops")))
  })

  # Divert stderr messages away from test runner output while testing
  err_file <- tempfile()
  err_con <- file(err_file, open = "wt")
  sink(err_con, type = "message")
  on.exit({
    try(sink(NULL, type = "message"), silent = TRUE)
    try(close(err_con), silent = TRUE)
    unlink(err_file)
  }, add = TRUE)

  run_mcp_stdio(con = in_con, test_mode = TRUE, auth = mock_auth, silent = TRUE, out_con = out_con)

  expect_length(out_text, 2L)
  for (ln in out_text) {
    expect_false(grepl("STRAY_STDOUT_NOISE|MORE_NOISE", ln))
    parsed <- jsonlite::fromJSON(ln, simplifyVector = FALSE)
    expect_equal(parsed$jsonrpc, "2.0")
  }
})

test_that("inst/mcp/run_server.cmd does not swap OS fd 1 and fd 2 (3>&1 1>&2 2>&3)", {
  cmd_path <- testthat::test_path("..", "..", "inst", "mcp", "run_server.cmd")
  testthat::skip_if_not(file.exists(cmd_path), "inst/mcp/run_server.cmd not present")

  cmd_lines <- readLines(cmd_path, warn = FALSE)
  exec_lines <- cmd_lines[!grepl("^\\s*REM\\b", cmd_lines, ignore.case = TRUE)]
  exec_txt <- paste(exec_lines, collapse = "\n")
  expect_false(grepl("3>&1\\s+1>&2\\s+2>&3", exec_txt, perl = TRUE))
  expect_match(exec_txt, "MattermostR::run_mcp_stdio\\(silent = TRUE\\)")
})

test_that("Windows end-to-end run_server.cmd keeps curl.dll REprintf off JSON-RPC stdout", {
  testthat::skip_if_not(identical(.Platform$OS.type, "windows"), "Windows-only cmd wrapper test")
  cmd_path <- normalizePath(
    testthat::test_path("..", "..", "inst", "mcp", "run_server.cmd"),
    winslash = "\\",
    mustWork = FALSE
  )
  pkg_root <- normalizePath(testthat::test_path("..", ".."), winslash = "\\", mustWork = FALSE)
  testthat::skip_if_not(file.exists(cmd_path) && file.exists(file.path(pkg_root, "DESCRIPTION")),
                        "Source tree not available")

  rscript_exe <- file.path(R.home("bin"), "Rscript.exe")
  r_exe <- file.path(R.home("bin"), "R.exe")
  testthat::skip_if_not(file.exists(rscript_exe) && file.exists(r_exe), "R binaries not found")

  # Install edited MattermostR into an isolated temp library (never mutates user library)
  tmp_lib <- tempfile("mm_stdio_lib_")
  dir.create(tmp_lib, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(tmp_lib, recursive = TRUE, force = TRUE), add = TRUE)

  inst_rc <- system2(
    r_exe,
    c("CMD", "INSTALL", "--no-multiarch", "--no-docs", "--no-byte-compile",
      "-l", tmp_lib, pkg_root),
    stdout = FALSE,
    stderr = FALSE
  )
  expect_equal(inst_rc, 0L)

  in_file <- tempfile("mm_in_", fileext = ".jsonl")
  out_file <- tempfile("mm_out_", fileext = ".jsonl")
  err_file <- tempfile("mm_err_", fileext = ".log")
  on.exit(unlink(c(in_file, out_file, err_file), force = TRUE), add = TRUE)

  # id=3 invokes mm_list_channels against localhost:1 (dummy, never hits live Mattermost),
  # forcing httr2 -> curl.dll initialization and C-level REprintf on OS fd 2.
  writeLines(c(
    '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}',
    '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}',
    '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"mm_list_channels","arguments":{}}}'
  ), in_file)

  old_libs <- Sys.getenv("R_LIBS", "")
  new_libs <- if (nzchar(old_libs)) paste(tmp_lib, old_libs, sep = ";") else tmp_lib

  withr::with_envvar(c(
    GGBO_RSCRIPT = rscript_exe,
    R_LIBS = new_libs,
    MATTERMOST_URL = "http://127.0.0.1:1",
    MATTERMOST_TOKEN = "dummy_offline_test_token"
  ), {
    rc <- system2(
      "cmd.exe",
      c("/c", shQuote(cmd_path)),
      stdin = in_file,
      stdout = out_file,
      stderr = err_file
    )
    expect_equal(rc, 0L)
  })

  stdout_lines <- readLines(out_file, warn = FALSE)
  stdout_lines <- stdout_lines[nzchar(trimws(stdout_lines))]
  expect_length(stdout_lines, 3L)

  # ZERO lines on stdout may begin with 'I' (Initiating curl...) or non-JSON text
  for (i in seq_along(stdout_lines)) {
    expect_false(startsWith(stdout_lines[i], "I"), info = stdout_lines[i])
    expect_false(grepl("Initiating curl|CURL_SSL_BACKEND", stdout_lines[i]), info = stdout_lines[i])
    parsed <- jsonlite::fromJSON(stdout_lines[i], simplifyVector = FALSE)
    expect_equal(parsed$jsonrpc, "2.0")
    expect_equal(parsed$id, i)
  }

  # Verify the third response is a valid JSON-RPC tool response (after curl.dll loaded)
  r3 <- jsonlite::fromJSON(stdout_lines[3L], simplifyVector = FALSE)
  expect_true(is.list(r3$result))
  expect_true(isTRUE(r3$result$isError))
})
