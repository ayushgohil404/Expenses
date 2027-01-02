# Import compatibility

- [Splitwise Help](https://feedback.splitwise.com/forums/162446-general/suggestions/3096099-download-export-splitwise-data) documents group and friend CSV exports. [Published sample CSV](https://github.com/TheFacc/Splitwise-CSV-Analytics/blob/HEAD/public/sample-data.csv) has 81 transaction rows and member columns. QA used a local copy with participant names and descriptions replaced. The sample contains multiple currencies and rows with multiple creditors, which the importer validates separately.
- [Money Manager’s official spreadsheet layout](https://help.realbyteapps.com/hc/en-us/articles/360043536233-How-to-import-bulk-data-by-Excel-file) informed a fictional fixture. The app reads CSV converted from the spreadsheet. The fixture checks month-first dates, expense classification and skipped transfers.
- Splitwise group CSV includes net values rather than complete paid and owed details. Monetra estimates a personal share only under the disclosed single-payer assumption when the net values balance and there is one positive member balance. It requires explicit review. It does not import debts, contact labels or group memberships.

## Android share check

Android Files labeled the CSV as `text/comma-separated-values`. Monetra now accepts that type alongside `text/csv`. Tested Files → Share → Monetra on the HearthTest Android emulator with the native share receiver, the production import screen and a local Firebase account. Selected the importer’s column, reviewed the estimated shares and saved two fictional expenses. The emulator database contained ₹25 and ₹50. No physical handset was connected.

## CSV header recovery

Monetra reads UTF-8 and UTF-16 files with a byte order mark, checks comma, tab and semicolon delimiters, and recognizes a spreadsheet separator hint before the header. Splitwise participant columns can move within the export. A group total without participant columns produces a specific error.

When a personal CSV has unfamiliar column labels, use **Match your columns** to select the date, description and personal amount. Use the date-format selector for slash-separated dates. The preview still runs all row checks before saving.

## AI suggestions and split review

For unfamiliar headings, **Suggest columns with AI** sends only the labels the user approves. Transaction rows stay on-device. The user reviews the proposed mappings and can change them or complete them manually. An unavailable AI service leaves the manual controls available.

Select **Split** to review each bill in the regular expense editor. Splitwise supplies its original cost for this mode. Choose the payer, Monetra participants and shares before saving. The import does not create accounts, infer identities or bulk-publish bills. Use **Personal** for private expenses and estimated personal shares.
