-- Linehouse SaaS - Multi-tenant schema
-- Run this in Supabase SQL Editor or via supabase db push

-- Enable necessary extensions
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- ============================================
-- TABLES
-- ============================================

-- Tenants (businesses)
CREATE TABLE tenants (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  name TEXT NOT NULL,
  slug TEXT NOT NULL UNIQUE,
  logo_url TEXT,
  primary_color TEXT DEFAULT '#0EA5E9',
  contact_email TEXT,
  phone TEXT,
  address TEXT,
  timezone TEXT DEFAULT 'Europe/London',
  subscription_status TEXT DEFAULT 'trialing' CHECK (subscription_status IN ('trialing', 'active', 'past_due', 'cancelled', 'suspended')),
  plan TEXT DEFAULT 'starter' CHECK (plan IN ('starter', 'growth', 'pro')),
  stripe_customer_id TEXT,
  stripe_subscription_id TEXT,
  trial_ends_at TIMESTAMPTZ,
  business_hours JSONB DEFAULT '{"mon":["09:00-17:00"],"tue":["09:00-17:00"],"wed":["09:00-17:00"],"thu":["09:00-17:00"],"fri":["09:00-17:00"],"sat":[],"sun":[]}'::jsonb,
  notification_prefs JSONB DEFAULT '{"email":true,"sms":false}'::jsonb,
  tagline TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Users linked to Supabase auth.users
CREATE TABLE users (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  tenant_id UUID REFERENCES tenants(id) ON DELETE SET NULL,
  role TEXT NOT NULL CHECK (role IN ('platform_owner', 'owner', 'staff', 'customer')),
  full_name TEXT,
  email TEXT NOT NULL,
  phone TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Platform-wide service categories
CREATE TABLE service_categories (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  name TEXT NOT NULL UNIQUE,
  tagline TEXT,
  sort_order INT DEFAULT 0,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Platform-wide master services catalog
CREATE TABLE master_services (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  category_id UUID NOT NULL REFERENCES service_categories(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  unit TEXT NOT NULL,
  default_price DECIMAL(10,2) NOT NULL,
  description TEXT,
  sort_order INT DEFAULT 0,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Tenant-specific services (copied from master or custom)
CREATE TABLE services (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
  master_service_id UUID REFERENCES master_services(id) ON DELETE SET NULL,
  name TEXT NOT NULL,
  unit TEXT NOT NULL,
  price DECIMAL(10,2) NOT NULL,
  description TEXT,
  active BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Add-ons (per tenant, optionally linked to a service)
CREATE TABLE addons (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
  service_id UUID REFERENCES services(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  price DECIMAL(10,2) NOT NULL,
  description TEXT,
  active BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Bookings
CREATE TABLE bookings (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
  customer_id UUID REFERENCES users(id) ON DELETE SET NULL,
  service_id UUID NOT NULL REFERENCES services(id) ON DELETE RESTRICT,
  addon_ids UUID[] DEFAULT '{}',
  booking_date DATE NOT NULL,
  time_slot TEXT NOT NULL,
  status TEXT DEFAULT 'pending' CHECK (status IN ('pending', 'confirmed', 'in_progress', 'completed', 'cancelled')),
  address TEXT,
  notes TEXT,
  internal_notes TEXT,
  total_price DECIMAL(10,2) NOT NULL,
  reference_code TEXT NOT NULL,
  customer_name TEXT,
  customer_email TEXT,
  customer_phone TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Audit logs
CREATE TABLE audit_logs (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  tenant_id UUID REFERENCES tenants(id) ON DELETE SET NULL,
  actor_id UUID REFERENCES users(id) ON DELETE SET NULL,
  action TEXT NOT NULL,
  target_table TEXT,
  target_id UUID,
  metadata JSONB DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Staff invites (pending)
CREATE TABLE staff_invites (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
  email TEXT NOT NULL,
  invited_by UUID REFERENCES users(id) ON DELETE SET NULL,
  token TEXT NOT NULL UNIQUE DEFAULT encode(gen_random_bytes(32), 'hex'),
  expires_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() + INTERVAL '7 days'),
  accepted_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- ============================================
-- INDEXES
-- ============================================
CREATE INDEX idx_tenants_slug ON tenants(slug);
CREATE INDEX idx_users_tenant ON users(tenant_id);
CREATE INDEX idx_users_role ON users(role);
CREATE INDEX idx_services_tenant ON services(tenant_id);
CREATE INDEX idx_services_active ON services(tenant_id, active);
CREATE INDEX idx_addons_tenant ON addons(tenant_id);
CREATE INDEX idx_bookings_tenant ON bookings(tenant_id);
CREATE INDEX idx_bookings_status ON bookings(tenant_id, status);
CREATE INDEX idx_bookings_date ON bookings(tenant_id, booking_date);
CREATE INDEX idx_bookings_ref ON bookings(reference_code);
CREATE INDEX idx_audit_tenant ON audit_logs(tenant_id);
CREATE INDEX idx_audit_created ON audit_logs(created_at DESC);

-- ============================================
-- HELPER FUNCTIONS
-- ============================================

CREATE OR REPLACE FUNCTION generate_unique_slug(base_name TEXT)
RETURNS TEXT AS $$
DECLARE
  base_slug TEXT;
  candidate TEXT;
  counter INT := 0;
BEGIN
  base_slug := lower(regexp_replace(trim(base_name), '[^a-zA-Z0-9]+', '-', 'g'));
  base_slug := trim(both '-' from base_slug);
  IF base_slug = '' THEN
    base_slug := 'tenant';
  END IF;
  candidate := base_slug;
  WHILE EXISTS (SELECT 1 FROM tenants WHERE slug = candidate) LOOP
    counter := counter + 1;
    candidate := base_slug || '-' || counter;
  END LOOP;
  RETURN candidate;
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION generate_reference_code()
RETURNS TEXT AS $$
BEGIN
  RETURN upper(substr(md5(random()::text || clock_timestamp()::text), 1, 8));
END;
$$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION get_my_tenant_id()
RETURNS UUID AS $$
  SELECT tenant_id FROM users WHERE id = auth.uid();
$$ LANGUAGE sql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION get_my_role()
RETURNS TEXT AS $$
  SELECT role FROM users WHERE id = auth.uid();
$$ LANGUAGE sql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION is_platform_owner()
RETURNS BOOLEAN AS $$
  SELECT EXISTS (
    SELECT 1 FROM users WHERE id = auth.uid() AND role = 'platform_owner'
  );
$$ LANGUAGE sql SECURITY DEFINER STABLE;

CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER tenants_updated_at BEFORE UPDATE ON tenants FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER users_updated_at BEFORE UPDATE ON users FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER services_updated_at BEFORE UPDATE ON services FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER addons_updated_at BEFORE UPDATE ON addons FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER bookings_updated_at BEFORE UPDATE ON bookings FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE OR REPLACE FUNCTION set_booking_reference()
RETURNS TRIGGER AS $$
BEGIN
  IF NEW.reference_code IS NULL OR NEW.reference_code = '' THEN
    NEW.reference_code := generate_reference_code();
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER bookings_set_ref BEFORE INSERT ON bookings FOR EACH ROW EXECUTE FUNCTION set_booking_reference();

-- ============================================
-- ROW LEVEL SECURITY
-- ============================================

ALTER TABLE tenants ENABLE ROW LEVEL SECURITY;
ALTER TABLE users ENABLE ROW LEVEL SECURITY;
ALTER TABLE service_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE master_services ENABLE ROW LEVEL SECURITY;
ALTER TABLE services ENABLE ROW LEVEL SECURITY;
ALTER TABLE addons ENABLE ROW LEVEL SECURITY;
ALTER TABLE bookings ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE staff_invites ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Platform owners can do anything on tenants" ON tenants FOR ALL USING (is_platform_owner()) WITH CHECK (is_platform_owner());
CREATE POLICY "Owners can read/update their own tenant" ON tenants FOR SELECT USING (id = get_my_tenant_id());
CREATE POLICY "Owners can update their own tenant" ON tenants FOR UPDATE USING (id = get_my_tenant_id() AND get_my_role() = 'owner') WITH CHECK (id = get_my_tenant_id());
CREATE POLICY "Public can read active tenants by slug (for booking pages)" ON tenants FOR SELECT USING (subscription_status IN ('trialing', 'active'));

CREATE POLICY "Platform owners full access to users" ON users FOR ALL USING (is_platform_owner()) WITH CHECK (is_platform_owner());
CREATE POLICY "Users can read themselves" ON users FOR SELECT USING (id = auth.uid());
CREATE POLICY "Owners/staff can read users in their tenant" ON users FOR SELECT USING (tenant_id = get_my_tenant_id() AND get_my_role() IN ('owner', 'staff'));
CREATE POLICY "Owners can manage staff in their tenant" ON users FOR ALL USING (tenant_id = get_my_tenant_id() AND get_my_role() = 'owner') WITH CHECK (tenant_id = get_my_tenant_id() AND get_my_role() = 'owner');

CREATE POLICY "Anyone can read service categories" ON service_categories FOR SELECT USING (true);
CREATE POLICY "Platform owners manage categories" ON service_categories FOR ALL USING (is_platform_owner()) WITH CHECK (is_platform_owner());

CREATE POLICY "Anyone can read master services" ON master_services FOR SELECT USING (true);
CREATE POLICY "Platform owners manage master services" ON master_services FOR ALL USING (is_platform_owner()) WITH CHECK (is_platform_owner());

CREATE POLICY "Platform owners full access to services" ON services FOR ALL USING (is_platform_owner()) WITH CHECK (is_platform_owner());
CREATE POLICY "Tenant members can read their services" ON services FOR SELECT USING (tenant_id = get_my_tenant_id());
CREATE POLICY "Public can read active services for active tenants" ON services FOR SELECT USING (active = true AND EXISTS (SELECT 1 FROM tenants t WHERE t.id = services.tenant_id AND t.subscription_status IN ('trialing', 'active')));
CREATE POLICY "Owners can manage their services" ON services FOR ALL USING (tenant_id = get_my_tenant_id() AND get_my_role() = 'owner') WITH CHECK (tenant_id = get_my_tenant_id() AND get_my_role() = 'owner');

CREATE POLICY "Platform owners full access to addons" ON addons FOR ALL USING (is_platform_owner()) WITH CHECK (is_platform_owner());
CREATE POLICY "Tenant members can read their addons" ON addons FOR SELECT USING (tenant_id = get_my_tenant_id());
CREATE POLICY "Public can read active addons for active tenants" ON addons FOR SELECT USING (active = true AND EXISTS (SELECT 1 FROM tenants t WHERE t.id = addons.tenant_id AND t.subscription_status IN ('trialing', 'active')));
CREATE POLICY "Owners can manage their addons" ON addons FOR ALL USING (tenant_id = get_my_tenant_id() AND get_my_role() = 'owner') WITH CHECK (tenant_id = get_my_tenant_id() AND get_my_role() = 'owner');

CREATE POLICY "Platform owners full access to bookings" ON bookings FOR ALL USING (is_platform_owner()) WITH CHECK (is_platform_owner());
CREATE POLICY "Tenant owners/staff can manage their bookings" ON bookings FOR ALL USING (tenant_id = get_my_tenant_id() AND get_my_role() IN ('owner', 'staff')) WITH CHECK (tenant_id = get_my_tenant_id() AND get_my_role() IN ('owner', 'staff'));
CREATE POLICY "Anyone can insert a booking (public booking form)" ON bookings FOR INSERT WITH CHECK (EXISTS (SELECT 1 FROM tenants t WHERE t.id = bookings.tenant_id AND t.subscription_status IN ('trialing', 'active')));
CREATE POLICY "Customers can read their own bookings by ref + phone (handled in app)" ON bookings FOR SELECT USING (true);

CREATE POLICY "Platform owners can read all audit logs" ON audit_logs FOR SELECT USING (is_platform_owner());
CREATE POLICY "Owners can read their tenant audit logs" ON audit_logs FOR SELECT USING (tenant_id = get_my_tenant_id() AND get_my_role() = 'owner');
CREATE POLICY "Authenticated users can insert audit logs for their actions" ON audit_logs FOR INSERT WITH CHECK (actor_id = auth.uid() OR actor_id IS NULL);

CREATE POLICY "Owners can manage invites for their tenant" ON staff_invites FOR ALL USING (tenant_id = get_my_tenant_id() AND get_my_role() = 'owner') WITH CHECK (tenant_id = get_my_tenant_id() AND get_my_role() = 'owner');
CREATE POLICY "Platform owners full access to invites" ON staff_invites FOR ALL USING (is_platform_owner()) WITH CHECK (is_platform_owner());

-- ============================================
-- SEED DATA
-- ============================================

INSERT INTO service_categories (id, name, tagline, sort_order) VALUES
  ('a0000000-0000-0000-0000-000000000001', 'Laundry & Garment Care', 'Professional care for your clothes and textiles', 1),
  ('a0000000-0000-0000-0000-000000000002', 'House & Property Cleaning', 'Sparkling clean homes and commercial spaces', 2);

INSERT INTO master_services (category_id, name, unit, default_price, description, sort_order) VALUES
  ('a0000000-0000-0000-0000-000000000001', 'Wash & Fold', 'per bag (~6kg)', 15.00, 'Everyday laundry washed, dried and folded', 1),
  ('a0000000-0000-0000-0000-000000000001', 'Wash & Iron', 'per bag (~6kg)', 20.00, 'Laundry washed, dried and professionally ironed', 2),
  ('a0000000-0000-0000-0000-000000000001', 'Dry Cleaning', 'per item', 6.00, 'Professional dry cleaning for delicate garments', 3),
  ('a0000000-0000-0000-0000-000000000001', 'Ironing Only', 'per item', 2.50, 'Pressing and ironing service', 4),
  ('a0000000-0000-0000-0000-000000000001', 'Duvet & Bedding', 'per item', 14.00, 'Cleaning for duvets, pillows and bedding', 5),
  ('a0000000-0000-0000-0000-000000000001', 'Curtains & Upholstery', 'per panel', 12.00, 'Curtain and soft furnishing cleaning', 6),
  ('a0000000-0000-0000-0000-000000000001', 'Shoe Cleaning', 'per pair', 8.00, 'Professional shoe cleaning and care', 7),
  ('a0000000-0000-0000-0000-000000000001', 'Rug Cleaning', 'per sqm', 6.00, 'Deep cleaning for rugs and carpets', 8),
  ('a0000000-0000-0000-0000-000000000002', 'Standard Cleaning', 'per hour', 20.00, 'Regular domestic cleaning service', 1),
  ('a0000000-0000-0000-0000-000000000002', 'Deep Cleaning', 'per hour', 28.00, 'Thorough deep clean of all areas', 2),
  ('a0000000-0000-0000-0000-000000000002', 'End of Tenancy Cleaning', 'fixed per property', 140.00, 'Full end-of-tenancy clean to inventory standard', 3),
  ('a0000000-0000-0000-0000-000000000002', 'Move In/Move Out Cleaning', 'per hour', 25.00, 'Cleaning for moving in or out of a property', 4),
  ('a0000000-0000-0000-0000-000000000002', 'Spring Cleaning', 'per hour', 24.00, 'Seasonal deep spring clean', 5),
  ('a0000000-0000-0000-0000-000000000002', 'Post-Construction Cleaning', 'per hour', 30.00, 'Cleaning after building or renovation work', 6),
  ('a0000000-0000-0000-0000-000000000002', 'Office/Commercial Cleaning', 'per hour', 22.00, 'Commercial and office cleaning', 7),
  ('a0000000-0000-0000-0000-000000000002', 'Carpet Cleaning', 'per room', 25.00, 'Professional carpet cleaning', 8),
  ('a0000000-0000-0000-0000-000000000002', 'Window Cleaning', 'per window', 4.00, 'Interior and exterior window cleaning', 9),
  ('a0000000-0000-0000-0000-000000000002', 'Oven Cleaning', 'per oven', 35.00, 'Deep oven and hob cleaning', 10);

-- Create a public Storage bucket named "logos" (2MB, image MIME types) in the Supabase dashboard.
