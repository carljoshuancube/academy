# Carl Joshua Ncube Hospitality Academy

The CJNHA student platform: a login-only site where students register, get approved, learn from lessons with questionnaires, earn points and keep a verified profile with a personal QR code.

**Live site:** https://cjnha-academy.vercel.app (deployed by Vercel on every push to `main`). GitHub Pages also works if switched on in Settings › Pages.

## How it works

- **Signed-out visitors** see only the feature tour. Skipping or finishing it leads to **Register** (or **Sign in**).
- **Registering** creates a login and a profile with a unique registration number (`CJN-26-XXXXXX`), a generated portrait (their photo, or a monogram) and a downloadable student ID card with a QR code. The student sends the number to the academy on WhatsApp (+263 77 428 0811).
- **Approval** happens in **Backstage → Approvals**. Until then the student only sees the "awaiting approval" screen.
- **Approved students** can use the whole site: Learn, Students, Ranks, Jobs, SOP library, CV and **Me** (profile, ID card, QR).
- **Sign in** with a registration number, an email address, or the admin username. The QR code opens `?login=<registration number>` with the number filled in.

## Points

Points are awarded by the database, never by the browser, so they can't be faked by refreshing:

| Action | Points (default) |
|---|---|
| Read an article to the end | 10 |
| Watch a video (90%+ played) | 15 |
| Listen to audio (90%+ played) | 15 |
| Each correct questionnaire answer | 5 (only improvements count on a retake) |
| Perfect questionnaire | +10 once |
| First sign-in of the day | 2 |

Change the values in **Backstage → Points**.

## Backstage (`#admin`)

- **Approvals:** approve or reject new registrations, then send a WhatsApp message.
- **Students & CVs:** every profile field, photo, mentor assessment, scores, status, and bonus points.
- **Lessons & quizzes:** articles, videos (YouTube or direct .mp4) and audio (.mp3), with a questionnaire editor.
- **Categories.**
- **Analytics:** active students, what they are reading, quiz scores, a live activity feed and a per-student table.
- **Points:** the values in the table above.

## Data

- **Database:** a Neon Postgres project (`cjnha-academy`) with Neon Auth and the Data API. The schema, security rules and functions are in [`db/schema.sql`](db/schema.sql).
- **Security:** row-level security keeps each student's private details (phone, email, ID number, next of kin) visible only to themselves and the admin. Classmates see the public profile only. Quiz answers are never sent to the browser before a student submits.
- **Student photos and profiles** live only in the database, behind the login. Nothing personal about students is stored in this repository. Upload headshots in Backstage → Students & CVs.
- **Register import:** the graduates from the cohort PDFs (Cohorts 1–3) were imported with accounts. Their temporary passwords were handed over privately and are not stored in this repository.
