# Glossary

**Workout**: one gym session of exercises and sets. Together with Runs, these are the only activities Timburr records.

**Saved workout**: a reusable plan of exercises a Workout can start from.
_Avoid_: routine (in the UI), template

**Superset**: two or more exercises done back to back as one block. Their sets alternate (A1, B1, A2, B2). Rest comes only after the last exercise of each round.

**Round**: one set of every exercise in a superset, taken in order.

**Drop set**: a set done right after the set before it, at a lower weight and with no rest between. It belongs to that set.

**Alternative**: one of the exercises a routine slot can hold, in order; the first is the default. Daniel can swap to any of them during a workout, or to any other exercise, which then joins the slot as an alternative. The exercise he actually does is the one recorded. Swapping never changes the default.
_Avoid_: backup exercise

**Machine**: a specific piece of equipment, such as the upstairs leg extension. It is not its own exercise: doing an exercise on another machine is the same exercise, with the machine written in that day's note. Its PRs and history mix machines.

**Skipped exercise**: an exercise in a workout that Daniel didn't do that day. None of its sets count, and skipping it never changes the routine.

**Health stats**: the numbers Google Health records for a strength workout: average heart rate, calories, duration, effort (1-10) and cardio load. They are optional. Heart rate, calories and duration fill in from an overlapping Fitbit session; what Daniel typed is never replaced.

## Running

**Run**: an outdoor run. Daniel runs only outside, so Timburr has no treadmill runs. Runs count toward running distance, time, weekly totals and goals. A Run exists only because Daniel recorded it, imported a file or typed it in. Recordings whose times overlap are one Run, wherever they came from.
_Avoid_: cardio, activity

**Interval run**: a Run made of fast reps and easy recoveries, either guided by an Interval plan or switched by hand (a free Interval run). It counts like any other Run and keeps a copy of the plan name and steps it ran. A Run without intervals is just a Run.
_Avoid_: speed work, workout

**Interval plan**: a saved, named list of Steps and Repeats for an Interval run, in running order.

**Repeat**: a group of Steps in an Interval plan that runs a set number of times in a row. One pass through it is a round. A Repeat holds only Steps, never another Repeat.
_Avoid_: block, set, loop

**Plan history**: every Interval run done with one Interval plan, newest first, compared by average rep pace and fastest rep. Editing the plan keeps its history. Deleting the plan removes its history, but not its Runs.

**Step**: one part of an Interval plan: a warm-up, rep, recovery or cool-down. Each step is a distance, a time, or open (it lasts until Daniel presses Next). A time step follows the clock, so standing still during a recovery doesn't make it longer.

**Target pace**: the pace Daniel means to run a Step at, set on the Step in its Interval plan.

**On target**: a Step run within 5 s/km of its Target pace, either way. A Run's on-target % is the share of its reps with a Target pace that were on target.

**Last time**: the pace Daniel actually ran a Step at in the newest Interval run of its plan that ran that Step, averaged over the Step's rounds. A Step whose kind or length has changed since has no Last time.

**Rep**: a fast step of an Interval run.
_Avoid_: interval, lap, split

**Recovery**: the easy step after a rep.
_Avoid_: rest

**Auto-detected run**: a running session the Fitbit noticed by itself, starting 10 to 20 minutes late and without a route. It never becomes a Run on its own: it only fills in the Run it overlaps.

**Run/walk**: a Run with walking breaks. It is a Run with a note, not its own type.

**Moving time**: the time spent moving during a Run, with pauses removed. A Run's duration and pace always mean moving time.
_Avoid_: active time

**Walking time**: the part of a Run's Moving time spent slower than about 7 km/h, so stops are never walking. Worked out from GPS speed, so it is an approximation, not Garmin's run/walk detection. It is a number on a Run, not Run/walk.

**Grade-adjusted pace**: the pace a Run would have had on flat ground for the same effort, from the climbs and drops of its smoothed altitude and the energy cost of running at each grade (Minetti et al. 2002). Uphill it is faster than the pace, downhill slower. A Run without altitude has none.
_Avoid_: GAP (except as the Run page's short label), effort pace

**Replay**: a Run's route watched back on satellite imagery over 3D terrain, from a tilted camera. Only a Run with a route has one. It needs a network connection.

**Elapsed time**: the clock time from a Run's start to its end, pauses included.

**Best effort**: the fastest time for a standard distance (400 m, 1 km, 1 mile, 5 km, 10 km, half marathon) within any part of one Run.

**PR**: the best result ever. For a Run distance, it's the fastest best effort. For an exercise, it's the heaviest weight, best estimated 1RM, best session volume, most reps or longest time.
_Avoid_: personal best, record

**Max HR**: the highest heart rate Daniel can reach. HR zones are set from it.

**HR zone**: one of five equal bands of Max HR, from 50% to 100%. Zone 1 is the easiest.

**Pace zone**: one of six bands of pace, named like Strava's: Zone 1 · Recovery, Zone 2 · Endurance, Zone 3 · Tempo, Zone 4 · Threshold, Zone 5 · VO2 Max and Zone 6 · Anaerobic. They are fixed shares of a threshold pace, the predicted 10 km pace from the Best efforts of the 90 days before. A Run uses the zones in force when it started. Without a 10 km prediction there are no pace zones; Daniel never sets them.

**Recording**: what Daniel captures live with the phone: GPS for a Run, plus the heart rate band when connected. It is saved as it goes, and finishing it makes a Run. The same word covers what any source (file, Health Connect, live) hands to the Run store.

**Lap**: a stretch of a Run between two presses of the Lap button (the first starts at the start, the last ends with the Run). A lap shows time and distance. An Interval run has reps instead of laps.

**HR band**: the Bluetooth heart rate band (the Fitbit Air) that streams live heart rate during a Recording. Daniel chooses it once on the recording setup screen and it is remembered; a Recording never picks one on its own.

**Relative Effort**: how hard a Run was. Minutes in each HR zone times the zone number, summed, so an hour in zone 2 counts 120. A Run with no heart rate counts its Moving time as zone 2 and shows no Relative Effort.

**Fitness / Fatigue / Form**: the training-load curves on Progress, from each day's Relative Effort. Fitness is the 42-day average, Fatigue the 7-day average, and Form is Fitness minus Fatigue: negative when tired, positive when fresh.

**Matched route**: Runs over the same outdoor route, in the same direction and about the same length. Timburr groups them from the stored route, and the group page charts Moving time on it.

**Shoe**: a pair of running shoes. Each Run belongs to at most one, and new Runs get the default pair. A pair's distance is the sum of its Runs. Retiring a pair keeps its Runs.

**Goal**: a weekly or yearly distance target for Runs. Either can be left unset.

**Year recap**: the story of one calendar year of Runs and Workouts, shown in December and January. The app calls it "Your 2026".
_Avoid_: wrapped

**Runner type**: when most of a year's Runs start: early bird (04:00 to 10:00), daylight (10:00 to 18:00) or night (18:00 to 04:00).

**Load stage**: what a year's lifted volume earns in the Year recap: a log, a steel beam from 100,000 kg, concrete pillars from 1,000,000 kg. It starts over each year.
