# Goodshop online database and seller login

The site is a static GitHub Pages app. Supabase provides its free-tier database and seller authentication; GitHub Pages only serves the website. No service-role key belongs in the website.

## 1. Create the Supabase project

1. The site is connected to the Supabase project configured in [`supabase-config.js`](supabase-config.js). In its [SQL Editor](https://supabase.com/dashboard/project/gequrdtosrqliqftlfjv/sql/new), run all of [`supabase/schema.sql`](supabase/schema.sql) to create the tables, order functions, and row-level security policies.
2. The project's URL and **publishable** key are already configured. This key is designed to be public; row-level security protects seller data. Never put a `service_role` or secret key in website code.
3. If you later rotate the publishable key, update `anonKey` in `supabase-config.js` and commit that change to `main`; the Pages workflow redeploys automatically.

## 2. Create seller access

1. In **Authentication → Providers → Email**, turn off public sign-ups. Then open **Authentication → Users → Add user** and create your email/password login. (You are the only seller account; customers do not need accounts.)
2. In **SQL Editor**, run the following, replacing the email with the seller email used above:

   ```sql
   insert into public.sellers (user_id)
   select id from auth.users where email = lower('you@example.com')
   on conflict (user_id) do nothing;
   ```

3. Open the shop URL, choose **Seller login**, and sign in with that email and password.
4. Add products in the seller dashboard. Customers can browse and order them at that same URL; their orders and stock updates are stored in Supabase and visible only to the approved seller.

If you edit `supabase-config.js` in GitHub’s browser editor, use **Commit changes** to `main` and wait for the **Deploy static content to Pages** workflow to finish.

## What this demo checkout does (and does not do)

Checkout writes the customer's name, email, purchased items, calculated total, and order status to Supabase. Inventory is checked and decremented transactionally in the database. Buyers do **not** pay online: there is no payment provider, tax/shipping calculation, order email, or spam protection yet. Add a payment provider and server-side protections before accepting real payments or relying on this for production commerce.
