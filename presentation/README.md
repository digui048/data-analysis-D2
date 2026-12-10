# Oral presentation

10-minute talk (maximum set by the assignment) given by the three of us.

| File | What it is |
|---|---|
| [`Delivery2_Presentation.pptx`](Delivery2_Presentation.pptx) | The deck: 11 slides with the full script in the speaker notes (who speaks, how long, and what to say) |
| [`presentation_tables.xlsx`](presentation_tables.xlsx) | The data of every table and chart of the deck, one sheet per visual, plus a `Guide` sheet with the steps to build each one |

The tables and charts are made by hand in Excel and pasted into the deck. Every slot is a dashed box that names
its sheet and cell range. The numbers come from `output/tables/` and match the report.

## Speakers and timing

| Slide | Speaker | Time | Message | Visual (Excel sheet) |
|---|---|---|---|---|
| 1 | Dídac | 0:15 | Should the stronger boost be rolled out? | – |
| 2 | Dídac | 0:50 | Half of the players got a stronger boost for four months | Timeline (in the deck) |
| 3 | Dídac | 0:50 | A and B were comparable, so the gaps come from the boost | Table `S3 Fair comparison` |
| 4 | Mario | 1:10 | The boost works: A won and paid much more, but played less | Table `S4 AB results` |
| 5 | Mario | 1:05 | Every day of the test, A's players paid about three times more | 2 daily line charts `S5 Daily ARPU and conversion` |
| 6 | Mario | 1:05 | The revenue gain shrinks while the loss of players grows | 2 daily line charts `S6 Daily gap` |
| 7 | Ton | 1:00 | Bulgaria drives the extra boost use, but the gain holds everywhere | 2 column charts with 95% CI `S7 Bulgaria` |
| 8 | Ton | 0:50 | Easter eggs: difficulty walls, big spenders and odd data | Column chart `S8 Difficulty walls` |
| 9 | Ton | 0:45 | What we would change in the experimental setup | – |
| 10 | Dídac | 0:50 | For and against | – |
| 11 | Dídac | 0:40 | Roll it out gradually, with a holdout and guardrails | – |

Total about 9:20, which leaves some margin under the 10 minutes. Dídac speaks for about 3:25, Mario for 3:20 and Ton for 2:35.

Four extra sheets are not tied to a slide yet. They can back up an answer in the questions or replace a visual:

- `ARPPU test period`: revenue per paying player during the test, A vs B with 95% CI (+55.5%), and the same before and after the test.
  Also daily ARPPU (7-day average) for the whole year, for a line chart: A's payers spent 14% more on each day they paid and paid on 37% more days.
- `Boosts used`: how many boosts each group used, per period and by day. One boost used is one level attempt played with a boost
  (`usedBoost = True`), the only boost data in the levels table. Per daily active player A used 33% more boosts during the test.
- `DAU payers vs non-payers`: active players per 100 players of each group, by day, for payers (bought during the test) and non-payers.
  During the test A's payers were active on 22% fewer of their days and its non-payers on 17% fewer, although non-payers never used the boost.
- `Success payers vs non-payers`: level success rate by day for the same groups. Only A's payers won more (34.5% vs 24.6%);
  A's non-payers won as often as B's. Together with the DAU sheet it tests the two explanations for the loss of play (boredom or pay to win).

Their numbers come from `R/10_presentation_extras.R` and `R/11_payers.R`, except daily ARPPU, which comes from `R/05_time_effects.R` (`time_daily.csv`).

## Building the visuals

1. Open `presentation_tables.xlsx` and follow the `Guide` sheet. Use blue `#257DE0` for A and orange `#F47230` for B in every chart.
2. Time series are shown **by day** (7-day average), as the professor asked, with the test period as a grey band.
3. Copy the chart or table, paste it on its slide over the dashed box, resize it to the box, and delete the box.
4. Delete the chart titles in Excel: the slide already has a heading above each slot.

## Rehearsal

The speaker notes hold the script for each slide, with the target time and the time at which the slide should end.
In PowerPoint, *Slide Show > Rehearse Timings* shows whether the talk fits in 10 minutes.
