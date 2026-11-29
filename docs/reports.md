# Reports

Reports helps agriculture office staff and managers plan farm visits and harvest follow-up, compare crop yields, and spot gaps in field data. The page is available to superusers. Dates use the project's local day.

- **Headline metrics** show registered farms and their recorded area, crop records, harvest entries, and field observations. The existing growing count uses expected harvest dates on or after today.
- **Yield** sums kilograms from harvest activities linked to each crop record and divides by the farm area in hectares. A cycle with no kilogram harvest or with null or zero area has no calculable yield. Yield assumes the crop covers the whole farm area. For each harvested crop type, the report shows how many cycles were harvested and how many have a calculable yield, together with the arithmetic mean and range of those yields. With at least two measurable cycles of a crop type, cycles at or below 75% of that crop's mean are flagged. The takeaway highlights the crop with the most measurable cycles. Harvest charts show kilogram and sack totals separately, with average kg/ha alongside kilogram totals. Sacks are never converted.
- **Harvest outlook** lists expected harvests from today through 30 days from today, inclusive, in date order. The area total adds the recorded farm area for each due crop cycle, so a farm with several due crops can contribute more than once. Missing or zero areas do not contribute. The six-month chart starts with the current calendar month.
- **Needs action** lists up to 10 records per group, with links to the complete filtered lists when more are present. A visit is due when no observation is dated from 14 days ago through today, including farms never observed. A harvest is overdue when its expected date is before today and no harvest activity of either unit is linked to its cycle. Corrections outstanding are observations in `needs_correction`. Waiting for review counts `pending_review` observations with `observed_on` strictly more than seven days ago.
- **Data quality** counts farms missing either coordinate, farms with recorded GPS accuracy above 30 m, farms with null or zero area, farms without an operator, and crop records without any linked observation. A trustworthy location has both coordinates and recorded GPS accuracy of 30 m or better.
- **Supporting charts** show crop record counts by crop, field activities over the existing 90-day reporting window, and all observations by review status.
- **By farm** shows recorded area, growing crops, recent field work, last activity, and all-time harvest totals by unit. Yield uses the cycle with the latest recorded harvest activity, breaking date ties by crop record ID. An em dash indicates that the latest cycle has no calculable kg/ha or that no harvest has been logged.

## Page layout (November 2026 redesign)

1. **Briefing band** (forest): four answers with links to their sections: headline crop yield and low-yield farms, harvests due in the next 30 days, open follow-ups and their largest group, farms with a trusted location.
2. **Performance**: yield strip plot (one line per crop, each dot is a crop cycle on that crop's own kg/ha scale, with the crop average, the low-yield zone below 75% of average shaded, and low cycles in red), plus harvested totals in kg and sacks.
3. **Harvest outlook**: dated list of cycles due in 30 days (within 7 days highlighted), plus a six-month column chart.
4. **Attention**: follow-up groups with counts (amber when open), plus data-quality meters.
5. **Details**: plantings, field work, review status and the by-farm table.

Yields and percentages are shown as whole numbers (one decimal below 100). Styles live under the `rp-` prefix in `web/field/static/field/workspace.css`.

## Export and farm map (November 2026)

- **CSV export:** `/reports/farms.csv` has one row per farm, using the same rows as the By-farm table plus coordinates and GPS accuracy. It is UTF-8 with a BOM so Excel opens it correctly. Raw numbers have no thousands separators. Text cells that start with `= + - @` are prefixed with `'` to block formula injection.
- **PDF:** there is no server-side PDF library. "Print or save as PDF" opens the browser's print dialog, and `@media print` rules in `workspace.css` lay the page out for A4.
- **Farm map (overview page):** uses Leaflet 1.9.4 from unpkg (pinned with SRI) and OpenStreetMap tiles, so it needs internet. Without it, the page shows a text fallback.
  - Dots: filled forest green means a trusted location (±30 m or better). Hollow amber means low or unknown accuracy.
  - Farms without coordinates are counted under the map, with a link to the admin.
  - Django sends `Referrer-Policy: same-origin`, and OSM blocks tile requests that arrive with no referer. The tile layer therefore sets `referrerPolicy: "strict-origin-when-cross-origin"`, which sends only the site origin.
  - For heavy production use, consider a tile provider with an agreement, per the OSM tile usage policy.
