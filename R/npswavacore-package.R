#' @keywords internal
"_PACKAGE"

## Functions from other packages are called as `pkg::fun()`.

## Column names used inside dplyr verbs.
utils::globalVariables(c(
  "Month", "PARKNAME", "REGION", "STATE", "STUSPS", "Statistic",
  "UNIT_CODE", "UNIT_NAME", "UnitCode", "Value", "Year", "active", "cluster_id",
  "coords_flag", "geometry", "park_unit", "source_latitude",
  "source_longitude", "source_state", "source_type", "state",
  "wsd_source_id"
))
