# Goodshop online database and seller login

The site is a static GitHub Pages app. Supabase provides its free-tier database and seller authentication; GitHub Pages only serves the website. No service-role key belongs in the website.

## 1. Create the Supabase project

1. Create a project at [supabase.com](https://supabase.com/) and wait for it to finish provisioning.
2. In **SQL Editor**, run all of [`supabase/schema.sql`](supabase/schema.sql).
3. In **Project Settings → API**, copy the **Project URL** and the **anon/public key**. Never use or publish the `service_role` or secret key.
4. Edit [`supabase-config.js`](supabase-config.js) in this repository and replace the empty `url` and `anonKey` values. The anon key is designed to be public; row-level security in the SQL file protects seller data.
5. Commit the config change to `main`; the Pages workflow will automatically redeploy.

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
