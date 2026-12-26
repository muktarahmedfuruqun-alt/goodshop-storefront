# Goodshop database, private messages, and product photos

The site is a static GitHub Pages app. Supabase provides its database, authentication, and product-image storage; GitHub Pages only serves the website. No service-role key belongs in the website.

## 1. Apply the database and storage setup

1. The site is connected to the project in [`supabase-config.js`](supabase-config.js). Open its [Supabase SQL Editor](https://supabase.com/dashboard/project/gequrdtosrqliqftlfjv/sql/new).
2. Open [`supabase/schema.sql`](supabase/schema.sql), copy the entire file, paste it into SQL Editor, and click **Run**. Run the entire updated file even if you previously ran an older version. It creates/upgrades the product, order, and private-message tables, applies row-level security, and creates the public-read / seller-upload-only `product-images` bucket.
3. The project's URL and **publishable** key are already configured. That key is meant to be public; row-level security protects seller data. Never put a `service_role` or secret key in website code.

## 2. Turn on customer email sign-in

1. In **Authentication → Providers → Email**, enable the Email provider, **Allow new users to sign up**, and email confirmations. Customers need verified accounts before creating a private conversation. Only the account you explicitly add as a seller below receives seller access; regular customer accounts cannot read other customers’ messages or upload product photos.
2. In **Authentication → URL Configuration → Redirect URLs**, allow `https://muktarahmedfuruqun-alt.github.io/goodshop-storefront/`. Supabase emails link customers back to that address.

## 3. Create and authorize the seller account

1. Open **Authentication → Users → Add user**. Create your email/password seller account and confirm its email.
2. In SQL Editor, run this statement, replacing the example with the exact seller email:

   ```sql
   insert into public.sellers (user_id)
   select id from auth.users where email = lower('you@example.com')
   on conflict (user_id) do nothing;
   ```

3. Open the [store](https://muktarahmedfuruqun-alt.github.io/goodshop-storefront/). **Seller login** is the small link at the bottom of the storefront. Add products and upload their photos from **Products**. Only approved sellers can write to storage; customers can view published product photos.

## 4. How private customer messaging works

1. A customer chooses **Message the shop**, enters their email, and opens the sign-in link Supabase emails them.
2. After signing in, they can start or continue their private conversation. The customer and the explicitly authorized seller can see that thread; other customers cannot read it.
3. The seller replies from **Messages** in the dashboard. Customers return to the same shop on the same device/browser and sign in with their email link to see the reply. The dashboard refreshes for new messages automatically.

If you edit `supabase-config.js` in GitHub's browser editor, commit to `main` and wait for **Deploy static content to Pages** to finish.

## Checkout limitations

Checkout writes the customer's name, email, purchased items, calculated total, and order status to Supabase. Inventory is checked and decremented transactionally in the database. Buyers do **not** pay online: there is no payment provider, tax/shipping calculation, order email, or spam protection yet. Add a payment provider and server-side protections before accepting real payments or relying on this for production commerce.
