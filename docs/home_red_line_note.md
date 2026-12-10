# Home screen banner / red text note

The original dashboard source did not contain a red standalone text line. It contained an always-visible starter-data information banner with blue styling. That banner has been removed from this patch so the dashboard is cleaner.

The Home screen also used red danger styling for the ordinary Supplier Payable metric and Expiring Soon indicator. These have been changed to amber warning styling; red is reserved for critical errors. If a red sentence or overflow strip still appears on the device, capture a screenshot of the Home screen. It is not identifiable from the current dashboard source alone and may be a runtime/layout message rather than an authored text widget.
