-- FOFO social feed foundation: posts, follows, likes and comments.
create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(trim(body)) between 1 and 2000),
  created_at timestamptz not null default now()
);
create table if not exists public.post_likes (
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(post_id,user_id)
);
create table if not exists public.post_comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(trim(body)) between 1 and 1000),
  created_at timestamptz not null default now()
);
create table if not exists public.user_follows (
  follower_id uuid not null references public.profiles(id) on delete cascade,
  followed_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(follower_id,followed_id),
  check (follower_id <> followed_id)
);
create index if not exists posts_created_at_idx on public.posts(created_at desc);
create index if not exists post_comments_post_created_idx on public.post_comments(post_id,created_at);
create index if not exists user_follows_followed_idx on public.user_follows(followed_id);
alter table public.posts enable row level security;
alter table public.post_likes enable row level security;
alter table public.post_comments enable row level security;
alter table public.user_follows enable row level security;
drop policy if exists "posts read authenticated" on public.posts;
create policy "posts read authenticated" on public.posts for select to authenticated using(true);
drop policy if exists "users create own posts" on public.posts;
create policy "users create own posts" on public.posts for insert to authenticated with check(user_id=auth.uid());
drop policy if exists "authors delete own posts" on public.posts;
create policy "authors delete own posts" on public.posts for delete to authenticated using(user_id=auth.uid() or public.is_admin());
drop policy if exists "likes read authenticated" on public.post_likes;
create policy "likes read authenticated" on public.post_likes for select to authenticated using(true);
drop policy if exists "users like as self" on public.post_likes;
create policy "users like as self" on public.post_likes for insert to authenticated with check(user_id=auth.uid());
drop policy if exists "users unlike own likes" on public.post_likes;
create policy "users unlike own likes" on public.post_likes for delete to authenticated using(user_id=auth.uid());
drop policy if exists "comments read authenticated" on public.post_comments;
create policy "comments read authenticated" on public.post_comments for select to authenticated using(true);
drop policy if exists "users comment as self" on public.post_comments;
create policy "users comment as self" on public.post_comments for insert to authenticated with check(user_id=auth.uid());
drop policy if exists "authors delete own comments" on public.post_comments;
create policy "authors delete own comments" on public.post_comments for delete to authenticated using(user_id=auth.uid() or public.is_admin());
drop policy if exists "follows read authenticated" on public.user_follows;
create policy "follows read authenticated" on public.user_follows for select to authenticated using(true);
drop policy if exists "users follow as self" on public.user_follows;
create policy "users follow as self" on public.user_follows for insert to authenticated with check(follower_id=auth.uid());
drop policy if exists "users unfollow as self" on public.user_follows;
create policy "users unfollow as self" on public.user_follows for delete to authenticated using(follower_id=auth.uid());
