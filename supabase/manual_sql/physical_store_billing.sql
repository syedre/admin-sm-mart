-- Physical-store POS sales. Separate from customer delivery orders.
create table if not exists public.physical_store_sales (
  id uuid primary key default gen_random_uuid(),
  sale_number bigint generated always as identity unique,
  total numeric(12,2) not null check (total >= 0),
  payment_method text not null check (payment_method in ('cash','upi','card','other')),
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create table if not exists public.physical_store_sale_items (
  id uuid primary key default gen_random_uuid(),
  sale_id uuid not null references public.physical_store_sales(id) on delete cascade,
  product_id uuid references public.products(product_id) on delete set null,
  product_name text not null,
  product_unit text not null,
  quantity numeric(12,3) not null check (quantity > 0),
  unit_price numeric(12,2) not null check (unit_price >= 0),
  line_total numeric(12,2) not null check (line_total >= 0)
);

alter table public.physical_store_sales enable row level security;
alter table public.physical_store_sale_items enable row level security;

grant select, insert on public.physical_store_sales, public.physical_store_sale_items to authenticated;

drop policy if exists "Admin reads physical store sales" on public.physical_store_sales;
create policy "Admin reads physical store sales" on public.physical_store_sales
 for select to authenticated using (lower(coalesce(auth.jwt() ->> 'email','')) = 'admin@gmail.com');
drop policy if exists "Admin reads physical store sale items" on public.physical_store_sale_items;
create policy "Admin reads physical store sale items" on public.physical_store_sale_items
 for select to authenticated using (exists (
   select 1 from public.physical_store_sales s where s.id = sale_id
   and lower(coalesce(auth.jwt() ->> 'email','')) = 'admin@gmail.com'
 ));

create or replace function public.create_physical_store_sale(p_items jsonb, p_payment_method text)
returns table(sale_id uuid, sale_number bigint, total numeric)
language plpgsql security definer set search_path = ''
as $$
declare
 v_item record;
 v_product record;
 v_sale_id uuid;
 v_sale_number bigint;
 v_total numeric(12,2) := 0;
 v_line numeric(12,2);
begin
 if auth.uid() is null or lower(coalesce(auth.jwt() ->> 'email','')) <> 'admin@gmail.com' then
   raise exception 'Only the store admin can create physical-store bills.';
 end if;
 if p_payment_method not in ('cash','upi','card','other') then raise exception 'Invalid payment method.'; end if;
 if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then raise exception 'Add at least one product.'; end if;

 -- Lock in deterministic order and validate stock before creating any sale rows.
 for v_item in
   select x.product_id::uuid product_id, sum(x.quantity)::numeric(12,3) quantity,
          max(x.unit_price)::numeric(12,2) unit_price
   from jsonb_to_recordset(p_items) as x(product_id text, quantity numeric, unit_price numeric)
   group by x.product_id order by x.product_id
 loop
   if v_item.product_id is null or v_item.quantity <= 0 or v_item.unit_price < 0 then raise exception 'Invalid product, quantity or price.'; end if;
   select p.product_id,p.name,p.unit,p.inventory_quantity,p.stock_quantity,p.is_active
     into v_product from public.products p where p.product_id=v_item.product_id for update;
   if not found or v_product.is_active is distinct from true then raise exception 'A selected product is unavailable.'; end if;
   if v_product.inventory_quantity is not null then
     if v_product.inventory_quantity < v_item.quantity then raise exception 'Insufficient stock for %.',v_product.name; end if;
   else
     if v_item.quantity <> trunc(v_item.quantity) then
       raise exception 'This product only tracks whole-unit stock. Enter a whole quantity for %.',v_product.name;
     end if;
     if v_product.stock_quantity < v_item.quantity then
       raise exception 'Insufficient stock for %.',v_product.name;
     end if;
   end if;
   v_line := round(v_item.quantity * v_item.unit_price,2);
   v_total := v_total + v_line;
 end loop;

 insert into public.physical_store_sales(total,payment_method,created_by)
 values (v_total,p_payment_method,auth.uid()) returning id,physical_store_sales.sale_number into v_sale_id,v_sale_number;

 for v_item in
   select x.product_id::uuid product_id, sum(x.quantity)::numeric(12,3) quantity,
          max(x.unit_price)::numeric(12,2) unit_price
   from jsonb_to_recordset(p_items) as x(product_id text, quantity numeric, unit_price numeric)
   group by x.product_id order by x.product_id
 loop
   select p.product_id,p.name,p.unit,p.inventory_quantity,p.stock_quantity
     into v_product from public.products p where p.product_id=v_item.product_id;
   v_line := round(v_item.quantity * v_item.unit_price,2);
   insert into public.physical_store_sale_items(sale_id,product_id,product_name,product_unit,quantity,unit_price,line_total)
   values(v_sale_id,v_product.product_id,v_product.name,coalesce(v_product.unit,'unit'),v_item.quantity,v_item.unit_price,v_line);
   if v_product.inventory_quantity is not null then
     update public.products set inventory_quantity=inventory_quantity-v_item.quantity where product_id=v_item.product_id;
   else
     update public.products set stock_quantity=stock_quantity-v_item.quantity::integer where product_id=v_item.product_id;
   end if;
 end loop;
 return query select v_sale_id,v_sale_number,v_total;
end;
$$;
revoke all on function public.create_physical_store_sale(jsonb,text) from public,anon;
grant execute on function public.create_physical_store_sale(jsonb,text) to authenticated;
