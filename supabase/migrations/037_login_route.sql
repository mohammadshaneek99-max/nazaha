-- One login for every university: the app sends the typed address and learns how that university signs in.
-- Rollback: drop function public.nz_login_route(text); drop table nazaha.university_domains;
--   alter table nazaha.institutions drop column login_method;

-- How students of a joined university sign in. Having a Microsoft tenant is not enough to assume it.
alter table nazaha.institutions add column login_method text not null default 'password'
  check (login_method in ('microsoft', 'password'));
update nazaha.institutions set login_method = 'microsoft' where cardinality(ms_tenant_ids) > 0;

-- A university added from the owner panel with a Microsoft tenant signs in with Microsoft.
do $patch$
declare d text; n text;
begin
  d := pg_get_functiondef('public.nz_owner_create_institution(text,text,text,text,text,boolean)'::regprocedure);
  n := replace(replace(d, 'ms_domains, ms_auto_enroll)', 'ms_domains, ms_auto_enroll, login_method)'),
    'coalesce(p_auto_enroll, true))', 'coalesce(p_auto_enroll, true), case when v_tenant is null then ''password'' else ''microsoft'' end)');
  if n not like '%ms_auto_enroll, login_method)%' or n not like '%''microsoft'' end)%' then
    raise exception 'patch did not apply to nz_owner_create_institution';
  end if;
  execute n;
end $patch$;

-- Known universities, so an address from one that has not joined gets a clear answer.
-- Listing here grants nothing: signing in still needs a row in nazaha.institutions.
-- Source: github.com/Hipo/university-domains-list; addresses with no DNS record removed and current ones
-- added on 2026-12-22. Each university is checked again when it joins.
create table nazaha.university_domains (
  domain  text primary key check (domain = lower(domain)),
  name    text not null,
  country text not null check (country ~ '^[A-Z]{2}$')
);
alter table nazaha.university_domains enable row level security;
revoke all on nazaha.university_domains from public, anon, authenticated;

insert into nazaha.university_domains (domain, name, country) values
  ('aau.ac.ae', 'Al Ain University', 'AE'),
  ('adu.ac.ae', 'Abu Dhabi University', 'AE'),
  ('agu.ae', 'Al Ghurair University', 'AE'),
  ('ajman.ac.ae', 'Ajman University', 'AE'),
  ('alhosnu.ae', 'Alhosn University', 'AE'),
  ('aud.edu', 'American University in Dubai', 'AE'),
  ('aue.ae', 'American University in the Emirates', 'AE'),
  ('aus.edu', 'American University of Sharjah', 'AE'),
  ('buid.ac.ae', 'British University in Dubai', 'AE'),
  ('dmcg.edu', 'Dubai Medical College for Girls', 'AE'),
  ('dpc.edu', 'Dubai Pharmacy College', 'AE'),
  ('dubai.rit.edu', 'Rochester Institute of Technology, Dubai', 'AE'),
  ('emiratesacademy.edu', 'The Emirates Academy of Hotel Managment', 'AE'),
  ('gmu.ac.ae', 'Gulf Medical University', 'AE'),
  ('hbmsu.ac.ae', 'Hamdan Bin Mohammed Smart University', 'AE'),
  ('hct.ac.ae', 'Higher Colleges of Technology', 'AE'),
  ('ju.ac.ae', 'Jumeira University', 'AE'),
  ('khawarizmi.com', 'Al Khawarizmi International College', 'AE'),
  ('ku.ac.ae', 'Khalifa University of Science, Technology and Research', 'AE'),
  ('kustar.ac.ae', 'Khalifa University', 'AE'),
  ('mbzuai.ac.ae', 'Mohamed bin Zayed University of Artificial Intelligence (MBZUAI)', 'AE'),
  ('nyuad.nyu.edu', 'New York University, Abu Dhabi', 'AE'),
  ('rakmhsu.ac.ae', 'RAK Medical and Health Sciences University', 'AE'),
  ('rakmhsu.com', 'Rak Medical & Health Sciences University', 'AE'),
  ('sharjah.ac.ae', 'University of Sharjah', 'AE'),
  ('sia.ae', 'Scholars International Academy', 'AE'),
  ('skylineuniversity.ac.ae', 'Skyline University College', 'AE'),
  ('skylineuniversity.com', 'Skyline University College, Sharjah', 'AE'),
  ('sorbonne.ae', 'Paris-Sorbonne University Abu Dhabi', 'AE'),
  ('uaeu.ac.ae', 'United Arab Emirates University', 'AE'),
  ('ud.ac.ae', 'University Of Dubai', 'AE'),
  ('uowdubai.ac.ae', 'University of Wollongong - Dubai Campus', 'AE'),
  ('zu.ac.ae', 'Zayed University', 'AE'),
  ('aast.edu', 'Arab Academy for Science & Technology', 'EG'),
  ('akhbaracademy.edu.eg', 'Akhbar El Yom Academy', 'EG'),
  ('alex.edu.eg', 'Alexandria University', 'EG'),
  ('alexu.edu.eg', 'Alexandria University', 'EG'),
  ('aou.edu.eg', 'Arab Open University', 'EG'),
  ('asu.edu.eg', 'Ain Shams University', 'EG'),
  ('aswu.edu.eg', 'Aswan University', 'EG'),
  ('aucegypt.edu', 'American University in Cairo', 'EG'),
  ('aun.edu.eg', 'Assiut University', 'EG'),
  ('azhar.edu.eg', 'Al Azhar University', 'EG'),
  ('bsu.edu.eg', 'Beni Suef University', 'EG'),
  ('bu.edu.eg', 'Benha University', 'EG'),
  ('buc.edu.eg', 'Badr University in Cairo', 'EG'),
  ('bue.edu.eg', 'The British University in Egypt', 'EG'),
  ('cic-cairo.com', 'CIC - Canadian International College', 'EG'),
  ('cu.edu.eg', 'Cairo University', 'EG'),
  ('damanhour.edu.eg', 'Damanhour University', 'EG'),
  ('deraya.edu.eg', 'Deraya University', 'EG'),
  ('du.edu.eg', 'Damietta University', 'EG'),
  ('elshoroukacademy.edu.eg', 'El Shorouk Academy', 'EG'),
  ('eng.asu.edu.eg', 'Ain Shams University', 'EG'),
  ('fayoum.edu.eg', 'Fayoum University', 'EG'),
  ('fue.edu.eg', 'Future University in Egypt', 'EG'),
  ('futureuniversity.edu.eg', 'Future University', 'EG'),
  ('guc.edu.eg', 'German University in Cairo', 'EG'),
  ('helwan.edu.eg', 'Helwan University', 'EG'),
  ('hti.edu.eg', 'Higher Technological Institute', 'EG'),
  ('kfs.edu.eg', 'Kafr El-Sheikh University', 'EG'),
  ('mans.edu.eg', 'Mansoura University', 'EG'),
  ('menofia.edu.eg', 'Menoufia University', 'EG'),
  ('minia.edu.eg', 'Minia University', 'EG'),
  ('miuegypt.edu.eg', 'Misr International University', 'EG'),
  ('modern-academy.edu.eg', 'Modern Acadmy', 'EG'),
  ('msa.edu.eg', 'October University for Modern Sciences and Arts', 'EG'),
  ('msa.eun.eg', 'Modern Sciences & Arts University', 'EG'),
  ('mtc.edu.eg', 'Military Technical College', 'EG'),
  ('mti.edu.eg', 'Modern University For Technology and Information', 'EG'),
  ('must.edu.eg', 'Misr University for Sience and Technology', 'EG'),
  ('nu.edu.eg', 'Nile University', 'EG'),
  ('o6u.edu.eg', 'October 6 university', 'EG'),
  ('oust.edu.eg', 'Obour University for Science and Technology', 'EG'),
  ('psu.edu.eg', 'Port Said University', 'EG'),
  ('pua.edu.eg', 'Pharos International University', 'EG'),
  ('sadatacademy.edu.eg', 'Sadat Academy for Management Sciences', 'EG'),
  ('shams.edu.eg', 'Ain Shams University', 'EG'),
  ('sohag-univ.edu.eg', 'Sohag University', 'EG'),
  ('sohag.edu.eg', 'Sohag University', 'EG'),
  ('su.edu.eg', 'Sinai University', 'EG'),
  ('suez.edu.eg', 'Suez Canal University', 'EG'),
  ('suezuni.edu.eg', 'Suez University', 'EG'),
  ('svu.edu.eg', 'South Valley University', 'EG'),
  ('tanta.edu.eg', 'Tanta University', 'EG'),
  ('ufe.edu.eg', 'Université Française d''Égypte', 'EG'),
  ('usenghor-francophonie.org', 'Université Senghor d''Alexandrie', 'EG'),
  ('zu.edu.eg', 'Zagazig University', 'EG'),
  ('aabu.edu.jo', 'Al al-Bayt University', 'JO'),
  ('aambfs.edu.eg', 'Arab Academy for Management, Banking and Financial Sciences', 'JO'),
  ('aau.edu.jo', 'Amman Arab University for Higher Studies', 'JO'),
  ('ahu.edu.jo', 'Al Hussein Bin Talal University', 'JO'),
  ('ammanu.edu.jo', 'Al-Ahliyya Amman University', 'JO'),
  ('aou.edu.jo', 'Arab Open University', 'JO'),
  ('asu.edu.jo', 'Applied Science University', 'JO'),
  ('bau.edu.jo', 'Al-Balqa Applied University', 'JO'),
  ('gju.edu.jo', 'German Jordanian University', 'JO'),
  ('htu.edu.jo', 'Al Hussein Technical University', 'JO'),
  ('hu.edu.jo', 'Hashemite University', 'JO'),
  ('inu.edu.jo', 'Irbid National University', 'JO'),
  ('iu.edu.jo', 'Isra University', 'JO'),
  ('jadara.edu.jo', 'Jadara University', 'JO'),
  ('jpu.edu.jo', 'Jerash University', 'JO'),
  ('ju.edu.jo', 'University of Jordan', 'JO'),
  ('just.edu.jo', 'Jordan University of Science and Technology', 'JO'),
  ('meu.edu.jo', 'Middle East University', 'JO'),
  ('mutah.edu.jo', 'Mutah University', 'JO'),
  ('philadelphia.edu.jo', 'Philadelphia University', 'JO'),
  ('psut.edu.jo', 'Princess Sumaya University for Technology', 'JO'),
  ('ttu.edu.jo', 'Tafila Technical University', 'JO'),
  ('uop.edu.jo', 'University of Petra', 'JO'),
  ('wise.edu.jo', 'The World Islamic Sciences & Education University', 'JO'),
  ('yu.edu.jo', 'Yarmouk University', 'JO'),
  ('zpu.edu.jo', 'Zarka Private University', 'JO'),
  ('zu.edu.jo', 'Zarqa University', 'JO'),
  ('zuj.edu.jo', 'Al-Zaytoonah University of Jordan', 'JO'),
  ('alfaisal.edu', 'Alfaisal University', 'SA'),
  ('almaarifah.com', 'Knowledge International University', 'SA'),
  ('arabou.edu.sa', 'Arab Open University', 'SA'),
  ('bmc.edu.sa', 'Batterjee Medical College', 'SA'),
  ('bpc.edu.sa', 'Buraydah College for Applied Medical Sciences', 'SA'),
  ('bu.edu.sa', 'Al-baha University', 'SA'),
  ('cba.edu.sa', 'College of Busniess Admnistration', 'SA'),
  ('dah.edu.sa', 'Dar al Hekma College', 'SA'),
  ('dau.edu.sa', 'Dar Al-Uloom Colleges', 'SA'),
  ('dcc.edu.sa', 'Dammam Community College', 'SA'),
  ('effatcollege.edu.sa', 'Effat College', 'SA'),
  ('effatuniversity.edu.sa', 'Effat University', 'SA'),
  ('fbsu.edu.sa', 'Fahad Bin Sultan University', 'SA'),
  ('iau.edu.sa', 'Imam Abdulrahman Bin Faisal University', 'SA'),
  ('ibnsina.edu.sa', 'Ibn Sina National College for Medical Studies', 'SA'),
  ('imamu.edu.sa', 'Al-Imam Mohamed Ibn Saud Islamic University', 'SA'),
  ('ipa.edu.sa', 'Institute of Public Administration', 'SA'),
  ('iu.edu.sa', 'Islamic University of Medinah', 'SA'),
  ('jazanu.edu.sa', 'Jazan University', 'SA'),
  ('ju.edu.sa', 'Aljouf University', 'SA'),
  ('kau.edu.sa', 'King Abdulaziz University', 'SA'),
  ('kaust.edu.sa', 'King Abdullah University of Science and Technology', 'SA'),
  ('kfsc.edu.sa', 'King Fahd Security College', 'SA'),
  ('kfu.edu.sa', 'King Faisal University', 'SA'),
  ('kfupm.edu.sa', 'King Fahad University of Petroleum and Minerals', 'SA'),
  ('kku.edu.sa', 'King Khaled University', 'SA'),
  ('ksau-hs.edu.sa', 'King Saud bin Abdulaziz University for Health Sciences', 'SA'),
  ('ksu.edu.sa', 'King Saud University', 'SA'),
  ('ku.edu.sa', 'Alkharj University', 'SA'),
  ('mcst.edu.sa', 'Knowledge College for Science and Technology', 'SA'),
  ('mu.edu.sa', 'Majmaah University', 'SA'),
  ('nauss.edu.sa', 'Naif Arab University for Security Sciences', 'SA'),
  ('nbu.edu.sa', 'Northern Border University', 'SA'),
  ('nu.edu.sa', 'Najran University', 'SA'),
  ('pmu.edu.sa', 'Prince Mohammad Bin Fahd University', 'SA'),
  ('pnu.edu.sa', 'Princess Nourah Bint Abdulrahman University', 'SA'),
  ('psau.edu.sa', 'Prince Sattam Bin Abdulaziz University', 'SA'),
  ('psu.edu.sa', 'Prince Sultan University', 'SA'),
  ('qc.edu.sa', 'Qassim Private College', 'SA'),
  ('qu.edu.sa', 'Qassim University', 'SA'),
  ('rcjy.edu.sa', 'Royal Commission Colleges and Institutes', 'SA'),
  ('riyadh.edu.sa', 'Riyadh College of Dentistry and Pharmacy', 'SA'),
  ('saadcollege.com', 'Saad College of Nursing and Allied Health Sciences', 'SA'),
  ('seu.edu.sa', 'Saudi Electronic University', 'SA'),
  ('su.edu.sa', 'Shaqra University', 'SA'),
  ('taibahu.edu.sa', 'Taibah University', 'SA'),
  ('tu.edu.sa', 'Taif University', 'SA'),
  ('ub.edu.sa', 'University of Bisha', 'SA'),
  ('ud.edu.sa', 'University of Dammam', 'SA'),
  ('uhb.edu.sa', 'University of Hafr Al Batin', 'SA'),
  ('uj.edu.sa', 'University of Jeddah', 'SA'),
  ('um.edu.sa', 'AlMaarefa University', 'SA'),
  ('uoh.edu.sa', 'University of Hail', 'SA'),
  ('uqu.edu.sa', 'Umm Al-Qura University', 'SA'),
  ('ut.edu.sa', 'University of Tabuk', 'SA'),
  ('yu.edu.sa', 'Al Yamamah University', 'SA');

-- Returns only public facts about the university, never whether the address itself has an account.
create or replace function public.nz_login_route(p_email text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_email text := lower(trim(coalesce(p_email, '')));
  v_domain text := split_part(v_email, '@', 2);
  i nazaha.institutions;
  u nazaha.university_domains;
begin
  if v_email !~ '^[^@\s]{1,64}@[a-z0-9.-]{3,190}$' then
    raise exception 'NZ_BAD_EMAIL' using errcode = '22023';
  end if;

  select * into i from nazaha.institutions
  where v_domain = any(ms_domains)
     or v_domain = lower(email_domain)
     or v_domain like '%.' || lower(email_domain)
  order by length(email_domain) desc nulls last
  limit 1;
  if found then
    return jsonb_build_object(
      'status', 'joined',
      'institution', i.code,
      'name', i.name,
      'method', i.login_method,
      'tenant', i.ms_tenant_ids[1]);
  end if;

  select * into u from nazaha.university_domains
  where v_domain = domain or v_domain like '%.' || domain
  order by length(domain) desc
  limit 1;
  if found then
    return jsonb_build_object('status', 'not_joined', 'name', u.name, 'country', u.country);
  end if;
  return jsonb_build_object('status', 'unknown');
end $$;

revoke all on function public.nz_login_route(text) from public, anon, authenticated;
grant execute on function public.nz_login_route(text) to anon, authenticated, service_role;
