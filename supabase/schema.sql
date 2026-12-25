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
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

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
