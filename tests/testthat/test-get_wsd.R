test_that("get_wsd() errors clearly when the database file is missing", {
  expect_error(get_wsd(path = tempfile(fileext = ".xlsx")),
               "WSD file not found")
})

test_that("get_wsd(rapid = TRUE) keeps only the sources the park produces and still uses", {
  wsd_file <- wava_data_path("Water_Supply_Systems",
                             "NPS_Water_Systems_Database_Joined.xlsx")
  testthat::skip_if_not(file.exists(wsd_file),
                        paste0("no water supply database at \"", wsd_file,
                               "\" (data folder: ", data_dir_source(), ")"))
  testthat::skip_if_not(curl::has_internet(),
                        paste("get_wsd(rapid = TRUE): offline; it downloads NPS",
                              "park boundaries (NPS Data Store) and US state",
                              "boundaries (tigris)"))

  wsd <- get_wsd(rapid = TRUE)

  expect_s3_class(wsd, "sf")
  expect_gt(nrow(wsd), 0)
  expect_true(all(c("wsd_source_id", "park_unit", "source_type", "active") %in% names(wsd)))

  # What the filter drops
  excluded_types <- "municipal|hauled|tribal|purchased|consecutive|reclaimed"
  expect_false(any(is.na(wsd$source_type)))
  expect_false(any(grepl(excluded_types, wsd$source_type, ignore.case = TRUE)))
  expect_false(any(wsd$active %in% "inactive"))

  # What it keeps: every CONUS source that passes the rules and has its own
  # coordinates (sources filled from a park centroid can still drop out when
  # their park has no boundary)
  all_conus <- get_wsd(conus = TRUE, sf = FALSE)
  expected <- all_conus[!is.na(all_conus$source_type) &
                          !grepl(excluded_types, all_conus$source_type,
                                 ignore.case = TRUE) &
                          (is.na(all_conus$active) |
                             all_conus$active != "inactive"), ]
  expect_true(all(wsd$wsd_source_id %in% expected$wsd_source_id))
  with_coords <- expected$wsd_source_id[!is.na(expected$source_longitude) &
                                          !is.na(expected$source_latitude)]
  expect_true(all(with_coords %in% wsd$wsd_source_id))
})
