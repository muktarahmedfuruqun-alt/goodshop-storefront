# Goodshop database, guest messages, and product photos

The site is a static GitHub Pages app. Supabase provides its database, authentication, and product-image storage; GitHub Pages only serves the website. No service-role key belongs in the website.

## 1. Apply the database and storage setup

1. The site is connected to the project in [`supabase-config.js`](supabase-config.js). Open its [Supabase SQL Editor](https://supabase.com/dashboard/project/gequrdtosrqliqftlfjv/sql/new).
2. Open [`supabase/schema.sql`](supabase/schema.sql), copy the entire file, paste it into SQL Editor, and click **Run**. Run the entire updated file even if you previously ran an older version. It creates/upgrades the product, order, and private-message tables, blocks anonymous seller privileges, applies row-level security, and creates the public-read / seller-upload-only `product-images` bucket.
3. The project's URL and **publishable** key are already configured. That key is meant to be public; row-level security protects seller data. Never put a `service_role` or secret key in website code.

## 2. Enable guest messaging

1. In **Authentication → Sign In / Providers**, enable **Anonymous Sign-Ins**. Customers can then choose **Message the shop → Continue as guest** without email or email verification.
2. Keep the **Email** provider and password sign-in enabled for your seller login. Email confirmations and public email sign-ups are not needed for guest messaging; you can leave email sign-ups off.
3. Guest conversations are private to the anonymous Supabase user ID under row-level security. Guest access is tied to that browser's saved session: if a customer signs out, clears browser data, or switches devices, they cannot recover the old conversation. Anyone can create a guest account, so anonymous sign-in does not verify a real-world identity.

## 3. Create and authorize the seller account

1. Open **Authentication → Users → Add user**. Create or keep your email/password seller account.
2. In SQL Editor, run this statement, replacing the example with the exact seller email:

   ```sql
   insert into public.sellers (user_id)
   select id from auth.users where email = lower('you@example.com')
   on conflict (user_id) do nothing;
   ```

3. Open the [store](https://muktarahmedfuruqun-alt.github.io/goodshop-storefront/). **Seller login** is the small link at the bottom of the storefront. Sign in with your seller email/password. Only this explicitly approved account can use seller actions or write to storage; guest sessions are denied seller privileges by the database policies.

## 4. How private guest messaging works

1. A customer chooses **Message the shop**, then **Continue as guest**. Supabase creates a private anonymous account for that browser session.
2. They can start or continue their conversation while that session remains saved. The customer and the authorized seller can see that thread; other customer sessions cannot read it.
3. The seller replies from **Messages** in the dashboard. The customer returns to the same shop on the same browser session to see the reply. The dashboard refreshes for new messages automatically.

If you edit `supabase-config.js` in GitHub's browser editor, commit to `main` and wait for **Deploy static content to Pages** to finish.

## Netlify ZIP upload (no build step)

1. Download a fresh ZIP from the repository's `main` branch after the latest commit and extract it.
2. In the extracted `goodshop-storefront-main` folder, confirm `index.html` and `supabase-config.js` are side by side. The config already contains this project's Supabase URL and public publishable key; it does not require build-time environment variables.
3. In Netlify's manual deploy, upload the extracted folder that directly contains `index.html` (not the compressed ZIP and not its parent folder). Leave the build command blank; publish the folder as static files.
4. Open the deployed site's `supabase-config.js` URL in a browser and confirm it loads the config JavaScript. If the site still says it is not connected, the deployed folder is missing that file or is an older download.

Anonymous sign-ins can be abused to create many accounts or send spam. Add CAPTCHA and abuse controls before relying on guest messaging at high volume; the website does not currently implement a CAPTCHA challenge.

## Checkout limitations

Checkout writes the customer's name, email, purchased items, calculated total, and order status to Supabase. Inventory is checked and decremented transactionally in the database. Buyers do **not** pay online: there is no payment provider, tax/shipping calculation, order email, or spam protection yet. Add a payment provider and server-side protections before accepting real payments or relying on this for production commerce.
