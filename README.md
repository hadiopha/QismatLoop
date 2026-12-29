# QismatLoop — deployable starter

This is a real application starter, not a self-contained hosted website. It includes:
- English-first bilingual interface (English / Urdu)
- Supabase email magic-link authentication
- Contest listing and free-entry registration
- Server-side winner selection RPC (one winner per contest)
- Published winner history and prize-handover photo support
- Mobile-responsive layout

## Important scope
This package intentionally supports **free-entry contests only**. It does not collect entry fees, display a payment QR, or connect EasyPaisa. A transparent public draw does not by itself establish that a paid chance-based draw is lawful. Before enabling any paid-entry or payment-collection feature, obtain written legal clearance and payment-provider approval for the exact activity. Do not add payment credentials to frontend code.

## 1. Requirements
- Node.js 20+
- A Supabase project
- A deployed HTTPS domain for production email authentication

## 2. Install and run
```bash
npm install
cp .env.example .env
# Set VITE_SUPABASE_URL and VITE_SUPABASE_ANON_KEY in .env
npm run dev
```
For a production build:
```bash
npm run build
```
Deploy the generated `dist/` directory to a static host (for example Netlify, Vercel, or Cloudflare Pages). Set the same environment variables in the host dashboard.

## 3. Configure Supabase
1. Create a Supabase project.
2. In SQL Editor, run `supabase/schema.sql`.
3. In Authentication > URL Configuration, set your deployed site URL and allowed redirect URLs.
4. Enable Email OTP / magic link and configure your email provider.
5. Create a Storage bucket named `winner-proofs`. Set upload policies so only authenticated admins can upload; public read can be enabled only if winner proof images are intended to be public.
6. Create a test user through the website, then copy that user's UUID from Authentication > Users.
7. Add that UUID to the `admins` table using the commented SQL at the bottom of `schema.sql`.
8. Create your contests from the Supabase dashboard initially. The admin interface is a starter; production admin controls should be completed with server-verified role checks before public launch.

## 4. Admin safety
The `admins` table and SQL `is_admin()` function are the authority. Never trust a hidden button or a browser-side boolean as access control. The UI currently includes a placeholder admin view; wire it to a server-verified admin role before exposing it. Keep the Supabase service-role key secret and server-side only.

## 5. Current limitations to finish before launch
- Admin role UI and CRUD screens need to be connected to the database.
- Public profile creation needs a trigger or onboarding form to populate `profiles`.
- SMS OTP requires an approved SMS provider and Supabase phone-auth configuration.
- Gmail OAuth requires Google Cloud OAuth setup; email magic-link is configured in this starter.
- WhatsApp URL settings need a saved settings form and validation.
- Proof upload storage policies must be set securely.
- Add privacy policy, terms, contact details, abuse reporting, retention/deletion workflows, backups, monitoring and rate limits.
- Run security review and legal review before launch.

## 6. Data minimization
Only winner details are shown publicly. Entry records are private to the entrant and administrators, but they must be retained securely long enough to prevent duplicate entries, resolve disputes and demonstrate contest integrity. Define and publish a retention period before launch.
