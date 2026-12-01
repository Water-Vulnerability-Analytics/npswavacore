# Write the golden files for test-golden.R from the OLD code in
# nps_water_vulnerability, as it was before the split.
#
# Run from the npswavacore repo root, in a fresh R session (not with npswavacore
# loaded):
#   Rscript tests/testthat/fixtures/make_golden.R ../nps_water_vulnerability
#
# The baseline is pinned to one commit, `golden_commit` below: upstream/main of
# nps_water_vulnerability when npswavacore (then wavacore) was split out
# (2026-10-20). The golden files always come from that commit, whatever the
# playground clone is on, so later changes to the playground don't move the
# baseline. The script extracts
# that commit's setup.R and src/ into a temporary folder (`git archive`; the
# clone itself is not touched), links the playground's `data` folder into it,
# sources setup.R there as the old workflow did (about 70 packages plus every
# file in src/), and runs each case in golden_cases.R. It writes one
# golden/<id>.rds per case, golden/golden_info.txt saying where they came from,
# and golden/golden_env.csv (R and package versions, checksums of the data
# files) for test-golden.R to compare against when a case fails.
#
# Cases with `baseline = "package"` in golden_cases.R are the exception: their
# output was changed on purpose, so they come from npswavacore itself. Each runs
# in a separate R process with pkgload::load_all() on this npswavacore working
# tree and the same data folder (needs the callr and pkgload packages).
# golden_info.txt records the npswavacore commit, and whether R/, DESCRIPTION
# or NAMESPACE had uncommitted changes.
#
# Everything is written to a temporary folder first. golden/ is replaced only
# if every case ran, so a failed run leaves the old golden files as they were.
#
# This baseline is for checking the move out of the playground. Once
# development has moved off the playground, it is no longer the reference.
#
# Only regenerate the golden files on purpose (e.g. the source data changed and
# the team agreed); never to make a failing test pass.

golden_commit <- "b62f366"

args <- commandArgs(trailingOnly = TRUE)
old_repo <- normalizePath(
  if (length(args) > 0) args[1] else "../nps_water_vulnerability",
  mustWork = TRUE
)
fixtures <- normalizePath(file.path("tests", "testthat", "fixtures"),
                          mustWork = TRUE)
golden_dir <- file.path(fixtures, "golden")
pkg_root <- normalizePath(".")

if ("npswavacore" %in% loadedNamespaces()) {
  stop("npswavacore is loaded; run this in a fresh R session")
}
if (!dir.exists(file.path(old_repo, "data"))) {
  stop("no data folder or link in ", old_repo)
}

git <- function(...) {
  system2("git", c("-C", shQuote(old_repo), ...), stdout = TRUE)
}
golden_commit_full <- git("rev-parse", "--verify", "--quiet",
                          paste0(golden_commit, "^{commit}"))
if (length(golden_commit_full) == 0) {
  stop("commit ", golden_commit, " not found in ", old_repo,
       "; run git fetch upstream")
}
clone_head <- git("rev-parse", "--short", "HEAD")

# npswavacore itself, for the cases with `baseline = "package"`
pkg_git <- function(...) {
  system2("git", c("-C", shQuote(pkg_root), ...), stdout = TRUE)
}
pkg_head <- pkg_git("rev-parse", "--short", "HEAD")
pkg_dirty <- length(pkg_git("status", "--porcelain", "--",
                            "R", "DESCRIPTION", "NAMESPACE")) > 0
data_dir <- normalizePath(file.path(old_repo, "data"))

run_package_case <- function(case) {
  callr::r(function(pkg_root, case) {
    pkgload::load_all(pkg_root, quiet = TRUE)
    warns <- character()
    value <- withCallingHandlers(
      do.call(case$fun, case$args),
      warning = function(w) {
        warns <<- c(warns, conditionMessage(w))
        invokeRestart("muffleWarning")
      }
    )
    list(value = value, warns = warns)
  },
  args = list(pkg_root = pkg_root, case = case),
  env = c(callr::rcmd_safe_env(), WAVA_DATA_DIR = data_dir))
}

# the old code exactly as it was at the pinned commit
old_code <- file.path(tempfile("golden_"), "nps_water_vulnerability")
dir.create(old_code, recursive = TRUE)
archive <- tempfile(fileext = ".tar")
git("archive", "--format=tar", "-o", shQuote(archive), golden_commit,
    "setup.R", "src")
utils::untar(archive, exdir = old_code)
file.symlink(normalizePath(file.path(old_repo, "data")),
             file.path(old_code, "data"))

# the new golden files go here until every case has run
out_dir <- tempfile("golden_out_")
dir.create(out_dir)

setwd(old_code)
source("setup.R")

source(file.path(fixtures, "golden_cases.R"))

info <- c(
  paste("Written:", format(Sys.time(), "%Y-%m-%d %H:%M %Z")),
  paste("Old code: nps_water_vulnerability", golden_commit_full,
        "(pinned; setup.R and src/ extracted from that commit)"),
  paste("Playground clone was on:", clone_head, "(not used for the code)"),
  paste0("npswavacore, for cases marked [npswavacore]: ", pkg_head,
         if (pkg_dirty) " with uncommitted changes in R/, DESCRIPTION or NAMESPACE" else ""),
  paste("Data folder:", normalizePath("data")),
  paste("R:", R.version.string),
  "Package versions and data file checksums: golden_env.csv",
  ""
)

for (case in golden_cases) {
  from_package <- identical(case$baseline, "package")
  message("Running ", case$id, if (from_package) " with npswavacore" else "")
  report_error <- function(e) {
    message(case$id, " failed, so golden/ was not changed")
  }
  if (from_package) {
    result <- withCallingHandlers(run_package_case(case), error = report_error)
    value <- result$value
    warns <- result$warns
  } else {
    old_fun <- if (is.null(case$old_fun)) case$fun else case$old_fun
    warns <- character()
    value <- withCallingHandlers(
      do.call(old_fun, case$args),
      warning = function(w) {
        warns <<- c(warns, conditionMessage(w))
        invokeRestart("muffleWarning")
      },
      error = report_error
    )
  }
  saveRDS(value, file.path(out_dir, paste0(case$id, ".rds")))
  warn_text <- if (length(warns) > 0) {
    paste0(": ", paste(unique(warns), collapse = " | "))
  } else {
    ""
  }
  info <- c(info, sprintf("%s%s: %s, %d rows, %d warning(s)%s",
                          case$id, if (from_package) " [npswavacore]" else "",
                          class(value)[1], NROW(value),
                          length(warns), warn_text))
}

writeLines(info, file.path(out_dir, "golden_info.txt"))

# Recorded after the cases ran, so packages they loaded are included
packages <- sort(loadedNamespaces())
env <- rbind(
  data.frame(item = "R", name = "R", value = as.character(getRversion())),
  data.frame(item = "package", name = packages,
             value = vapply(packages, function(p) {
               as.character(utils::packageVersion(p))
             }, character(1))),
  data.frame(item = "data file", name = golden_data_files,
             value = unname(tools::md5sum(file.path("data",
                                                     golden_data_files))))
)
utils::write.csv(env, file.path(out_dir, "golden_env.csv"), row.names = FALSE)

# Every case ran: replace the old golden files with the new ones
unlink(list.files(golden_dir, full.names = TRUE))
dir.create(golden_dir, showWarnings = FALSE)
copied <- file.copy(list.files(out_dir, full.names = TRUE), golden_dir)
if (!all(copied)) stop("could not copy the golden files into ", golden_dir)
message("Golden files written to ", golden_dir)
