# Import compatibility

- [Splitwise Help](https://feedback.splitwise.com/forums/162446-general/suggestions/3096099-download-export-splitwise-data) documents group and friend CSV exports. [Published sample CSV](https://github.com/TheFacc/Splitwise-CSV-Analytics/blob/HEAD/public/sample-data.csv) has 81 transaction rows and member columns. QA used a local copy with participant names and descriptions replaced. The sample contains multiple currencies and rows with multiple creditors, which the importer validates separately.
- [Money Manager’s official spreadsheet layout](https://help.realbyteapps.com/hc/en-us/articles/360043536233-How-to-import-bulk-data-by-Excel-file) informed a fictional fixture. The app reads CSV converted from the spreadsheet. The fixture checks month-first dates, expense classification and skipped transfers.
- Splitwise group CSV includes net values rather than complete paid and owed details. Monetra estimates a personal share only under the disclosed single-payer assumption when the net values balance and there is one positive member balance. It requires explicit review. It does not import debts, contact labels or group memberships.

## Android share check

Android Files labeled the CSV as `text/comma-separated-values`. Monetra now accepts that type alongside `text/csv`. Tested Files → Share → Monetra on the HearthTest Android emulator with the native share receiver, the production import screen and a local Firebase account. Selected the importer’s column, reviewed the estimated shares and saved two fictional expenses. The emulator database contained ₹25 and ₹50. No physical handset was connected.
