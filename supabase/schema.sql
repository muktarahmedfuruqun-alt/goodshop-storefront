create extension if not exists pgcrypto with schema extensions;

create table if not exists public.sellers (
  user_id uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 80),
  description text not null default '' check (char_length(description) <= 2000),
  category text not null default 'Other' check (char_length(category) <= 80),
  price numeric(10, 2) not null check (price > 0),
  stock integer not null default 0 check (stock >= 0),
  emoji text not null default '📦',
  image text not null default '',
  image_path text not null default '',
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.products add column if not exists image_path text not null default '';

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  customer_name text not null check (char_length(customer_name) between 1 and 120),
  customer_email text not null check (char_length(customer_email) between 3 and 320),
  items jsonb not null check (jsonb_typeof(items) = 'array'),
  total numeric(10, 2) not null check (total > 0),
  status text not null default 'pending'
    check (status in ('pending', 'shipped', 'completed', 'cancelled')),
  created_at timestamptz not null default now()
);

create index if not exists orders_created_at_idx on public.orders (created_at desc);
create index if not exists products_active_created_at_idx on public.products (active, created_at desc);

create or replace function public.is_shop_seller()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.sellers
    where user_id = (select auth.uid())
      and coalesce((select auth.jwt() ->> 'is_anonymous'), 'false') <> 'true'
  );
$$;

revoke all on function public.is_shop_seller() from public;
grant execute on function public.is_shop_seller() to anon, authenticated;

alter table public.sellers enable row level security;
alter table public.products enable row level security;
alter table public.orders enable row level security;

drop policy if exists "Sellers can read their own seller access" on public.sellers;
create policy "Sellers can read their own seller access"
  on public.sellers for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists "Anyone can view active products" on public.products;
create policy "Anyone can view active products"
  on public.products for select to anon, authenticated
  using (active or (select public.is_shop_seller()));

drop policy if exists "Sellers can add products" on public.products;
create policy "Sellers can add products"
  on public.products for insert to authenticated
  with check ((select public.is_shop_seller()));

drop policy if exists "Sellers can edit products" on public.products;
create policy "Sellers can edit products"
  on public.products for update to authenticated
  using ((select public.is_shop_seller()))
  with check ((select public.is_shop_seller()));

drop policy if exists "Sellers can read orders" on public.orders;
create policy "Sellers can read orders"
  on public.orders for select to authenticated
  using ((select public.is_shop_seller()));

drop policy if exists "Sellers can update orders" on public.orders;
create policy "Sellers can update orders"
  on public.orders for update to authenticated
  using ((select public.is_shop_seller()))
  with check ((select public.is_shop_seller()));

grant select on public.products to anon, authenticated;
grant insert, update on public.products to authenticated;
grant select, update on public.orders to authenticated;
grant select on public.sellers to authenticated;

create or replace function public.place_shop_order(
  p_customer_name text,
  p_customer_email text,
  p_items jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_line jsonb;
  v_product public.products%rowtype;
  v_product_id uuid;
  v_quantity integer;
  v_total numeric(10, 2) := 0;
  v_items jsonb := '[]'::jsonb;
  v_order_id uuid;
begin
  if char_length(trim(coalesce(p_customer_name, ''))) not between 1 and 120 then
    raise exception 'Please enter your name.';
  end if;

  if char_length(trim(coalesce(p_customer_email, ''))) not between 3 and 320
     or trim(p_customer_email) !~* '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
    raise exception 'Please enter a valid email address.';
  end if;

  if coalesce(jsonb_typeof(p_items), '') <> 'array'
     or coalesce(jsonb_array_length(p_items), 0) not between 1 and 20 then
    raise exception 'Your cart is empty or contains too many items.';
  end if;

  for v_line in select value from jsonb_array_elements(p_items)
  loop
    begin
      v_product_id := (v_line ->> 'productId')::uuid;
      v_quantity := (v_line ->> 'quantity')::integer;
    exception when others then
      raise exception 'An item in your cart is invalid.';
    end;

    if v_quantity not between 1 and 99 then
      raise exception 'An item quantity is invalid.';
    end if;

    select * into v_product
      from public.products
      where id = v_product_id and active
      for update;

    if not found then
      raise exception 'A product in your cart is no longer available.';
    end if;

    if v_product.stock < v_quantity then
      raise exception 'Not enough stock for "%".', v_product.name;
    end if;

    update public.products
      set stock = stock - v_quantity, updated_at = now()
      where id = v_product.id;

    v_total := v_total + v_product.price * v_quantity;
    v_items := v_items || jsonb_build_array(jsonb_build_object(
      'productId', v_product.id,
      'name', v_product.name,
      'quantity', v_quantity,
      'price', v_product.price
    ));
  end loop;

  insert into public.orders (customer_name, customer_email, items, total)
    values (trim(p_customer_name), lower(trim(p_customer_email)), v_items, v_total)
    returning id into v_order_id;

  return jsonb_build_object('id', v_order_id, 'total', v_total);
end;
$$;

revoke all on function public.place_shop_order(text, text, jsonb) from public;
grant execute on function public.place_shop_order(text, text, jsonb) to anon, authenticated;

create or replace function public.update_shop_order_status(
  p_order_id uuid,
  p_status text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders%rowtype;
  v_item jsonb;
begin
  if not (select public.is_shop_seller()) then
    raise exception 'Seller access required.';
  end if;

  if p_status not in ('pending', 'shipped', 'completed', 'cancelled') then
    raise exception 'Invalid order status.';
  end if;

  select * into v_order
    from public.orders
    where id = p_order_id
    for update;

  if not found then
    raise exception 'Order not found.';
  end if;

  if v_order.status = 'cancelled' and p_status <> 'cancelled' then
    raise exception 'A cancelled order cannot be reopened.';
  end if;

  if v_order.status <> 'cancelled' and p_status = 'cancelled' then
    for v_item in select value from jsonb_array_elements(v_order.items)
    loop
      update public.products
        set stock = stock + (v_item ->> 'quantity')::integer,
            updated_at = now()
        where id = (v_item ->> 'productId')::uuid;
    end loop;
  end if;

  update public.orders set status = p_status where id = p_order_id;
end;
$$;

revoke all on function public.update_shop_order_status(uuid, text) from public, anon;
grant execute on function public.update_shop_order_status(uuid, text) to authenticated;

create table if not exists public.conversations (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null unique references auth.users (id) on delete cascade,
  customer_name text not null,
  customer_email text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.conversations alter column customer_email set default '';

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  sender_id uuid not null references auth.users (id) on delete cascade,
  sender_role text not null check (sender_role in ('customer', 'seller')),
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz not null default now()
);

create index if not exists conversations_updated_at_idx on public.conversations (updated_at desc);
create index if not exists messages_conversation_created_at_idx on public.messages (conversation_id, created_at);

alter table public.conversations enable row level security;
alter table public.messages enable row level security;

drop policy if exists "Customers and seller can view conversations" on public.conversations;
create policy "Customers and seller can view conversations"
  on public.conversations for select to authenticated
  using (customer_id = (select auth.uid()) or (select public.is_shop_seller()));

drop policy if exists "Participants can view conversation messages" on public.messages;
create policy "Participants can view conversation messages"
  on public.messages for select to authenticated
  using (
    exists (
      select 1
      from public.conversations c
      where c.id = conversation_id
        and (c.customer_id = (select auth.uid()) or (select public.is_shop_seller()))
    )
  );

grant select on public.conversations, public.messages to authenticated;
revoke insert, update, delete on public.conversations, public.messages from anon, authenticated;

create or replace function public.send_shop_message(
  p_body text,
  p_conversation_id uuid default null,
  p_customer_name text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_is_seller boolean;
  v_is_anonymous boolean := coalesce((select auth.jwt() ->> 'is_anonymous'), 'false') = 'true';
  v_email text;
  v_conversation_id uuid := p_conversation_id;
  v_sender_role text;
begin
  if v_user_id is null then
    raise exception 'Sign in before sending a message.';
  end if;

  if char_length(trim(coalesce(p_body, ''))) not between 1 and 2000 then
    raise exception 'Messages must be between 1 and 2,000 characters.';
  end if;

  v_is_seller := (select public.is_shop_seller());

  if v_is_seller then
    if v_conversation_id is null then
      raise exception 'Choose a customer conversation before replying.';
    end if;

    perform 1 from public.conversations
      where id = v_conversation_id
      for update;
    if not found then
      raise exception 'Conversation not found.';
    end if;
    v_sender_role := 'seller';
  else
    if v_is_anonymous then
      v_email := '';
    else
      v_email := lower(trim(coalesce((select auth.jwt() ->> 'email'), '')));
      if v_email = '' then
        raise exception 'An email address is required for this account to message the shop.';
      end if;
    end if;

    if v_conversation_id is null then
      insert into public.conversations (customer_id, customer_name, customer_email)
        values (
          v_user_id,
          case
            when v_is_anonymous then 'Guest ' || left(v_user_id::text, 8)
            else coalesce(nullif(trim(p_customer_name), ''), split_part(v_email, '@', 1))
          end,
          v_email
        )
        on conflict (customer_id) do nothing
        returning id into v_conversation_id;

      if v_conversation_id is null then
        select id into v_conversation_id
          from public.conversations
          where customer_id = v_user_id
          for update;
      end if;
    else
      perform 1 from public.conversations
        where id = v_conversation_id and customer_id = v_user_id
        for update;
      if not found then
        raise exception 'Conversation not found.';
      end if;
    end if;
    v_sender_role := 'customer';
  end if;

  insert into public.messages (conversation_id, sender_id, sender_role, body)
    values (v_conversation_id, v_user_id, v_sender_role, trim(p_body));

  update public.conversations set updated_at = now()
    where id = v_conversation_id;

  return v_conversation_id;
end;
$$;

revoke all on function public.send_shop_message(text, uuid, text) from public, anon;
grant execute on function public.send_shop_message(text, uuid, text) to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'product-images',
  'product-images',
  true,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp', 'image/gif']
)
on conflict (id) do update
  set public = excluded.public,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Anyone can view product images" on storage.objects;
create policy "Anyone can view product images"
  on storage.objects for select to anon, authenticated
  using (bucket_id = 'product-images');

drop policy if exists "Only sellers can upload product images" on storage.objects;
create policy "Only sellers can upload product images"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'product-images' and (select public.is_shop_seller()));

drop policy if exists "Only sellers can update product images" on storage.objects;
create policy "Only sellers can update product images"
  on storage.objects for update to authenticated
  using (bucket_id = 'product-images' and (select public.is_shop_seller()))
  with check (bucket_id = 'product-images' and (select public.is_shop_seller()));

drop policy if exists "Only sellers can remove product images" on storage.objects;
create policy "Only sellers can remove product images"
  on storage.objects for delete to authenticated
  using (bucket_id = 'product-images' and (select public.is_shop_seller()));
