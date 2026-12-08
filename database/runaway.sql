--
-- PostgreSQL database dump
--

\restrict Up2OlgGPxXji7v9A83rVkVd9RcF1RS1yy4BTw0Uyv9xHUFNwBEigtV6fSxKVy15

-- Dumped from database version 17.12
-- Dumped by pg_dump version 17.12

-- Started on 2026-12-07 09:24:01

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- TOC entry 258 (class 1255 OID 16620)
-- Name: compare_places(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.compare_places(p_place_id_1 integer, p_place_id_2 integer) RETURNS TABLE(criterion_name character varying, place_1_score numeric, place_2_score numeric)
    LANGUAGE plpgsql
    AS $$
BEGIN
    RETURN QUERY
    SELECT
        rc.name,
        ROUND(AVG(rt.score) FILTER (
            WHERE v.place_id = p_place_id_1
        ), 2),
        ROUND(AVG(rt.score) FILTER (
            WHERE v.place_id = p_place_id_2
        ), 2)
    FROM rating_criteria rc
    JOIN ratings rt ON rt.criterion_id = rc.criterion_id
    JOIN reviews r ON r.review_id = rt.review_id
    JOIN visits v ON v.visit_id = r.visit_id
    WHERE v.place_id IN (p_place_id_1, p_place_id_2)
    GROUP BY rc.criterion_id, rc.name
    ORDER BY rc.criterion_id;
END;
$$;


--
-- TOC entry 254 (class 1255 OID 16615)
-- Name: fn_auto_parent_visit(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_auto_parent_visit() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_place_type VARCHAR(10);
    v_parent_id INTEGER;
BEGIN
    SELECT place_type
    INTO v_place_type
    FROM places
    WHERE place_id = NEW.place_id;

    IF v_place_type = 'landmark' THEN

        SELECT city_id
        INTO v_parent_id
        FROM landmarks
        WHERE place_id = NEW.place_id;

    ELSIF v_place_type = 'city' THEN

        SELECT country_id
        INTO v_parent_id
        FROM cities
        WHERE place_id = NEW.place_id;

    ELSE
        RETURN NEW;
    END IF;

    INSERT INTO visits (
        user_id,
        place_id,
        first_visit_date,
        last_visit_date,
        is_automatic
    )
    VALUES (
        NEW.user_id,
        v_parent_id,
        NEW.first_visit_date,
        NEW.last_visit_date,
        TRUE
    )
    ON CONFLICT (user_id, place_id)
    DO UPDATE SET
        first_visit_date = LEAST(
            visits.first_visit_date,
            EXCLUDED.first_visit_date
        ),
        last_visit_date = GREATEST(
            visits.last_visit_date,
            EXCLUDED.last_visit_date
        );

    RETURN NEW;
END;
$$;


--
-- TOC entry 240 (class 1255 OID 16609)
-- Name: fn_update_review_timestamp(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_update_review_timestamp() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    NEW.updated_at := NOW();
    RETURN NEW;
END;
$$;


--
-- TOC entry 241 (class 1255 OID 16611)
-- Name: fn_validate_favorite(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_validate_favorite() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM visits
        WHERE user_id = NEW.user_id
          AND place_id = NEW.place_id
    ) THEN
        RAISE EXCEPTION
            'Ziyaret edilmemiş bir yer favorilere eklenemez.';
    END IF;

    RETURN NEW;
END;
$$;


--
-- TOC entry 242 (class 1255 OID 16613)
-- Name: fn_validate_rating_criterion(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fn_validate_rating_criterion() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_place_type VARCHAR(10);
    v_category VARCHAR(20);
BEGIN
    SELECT p.place_type
    INTO v_place_type
    FROM reviews r
    JOIN visits v ON r.visit_id = v.visit_id
    JOIN places p ON v.place_id = p.place_id
    WHERE r.review_id = NEW.review_id;

    SELECT category
    INTO v_category
    FROM rating_criteria
    WHERE criterion_id = NEW.criterion_id;

    IF v_category = 'common' THEN
        RETURN NEW;
    END IF;

    IF v_place_type IN ('country', 'city')
       AND v_category = 'geographic' THEN
        RETURN NEW;
    END IF;

    IF v_place_type = 'landmark'
       AND v_category = 'landmark' THEN
        RETURN NEW;
    END IF;

    RAISE EXCEPTION
        'Bu değerlendirme kriteri yer türüne uygun değildir.';
END;
$$;


--
-- TOC entry 257 (class 1255 OID 16619)
-- Name: get_country_city_score(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_country_city_score(p_country_id integer) RETURNS numeric
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_score NUMERIC;
BEGIN
    SELECT ROUND(AVG(get_place_score(c.place_id)), 2)
    INTO v_score
    FROM cities c
    WHERE c.country_id = p_country_id;

    RETURN v_score;
END;
$$;


--
-- TOC entry 255 (class 1255 OID 16617)
-- Name: get_place_score(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_place_score(p_place_id integer) RETURNS numeric
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_score NUMERIC;
BEGIN
    SELECT ROUND(AVG(review_score), 2)
    INTO v_score
    FROM (
        SELECT AVG(rt.score) AS review_score
        FROM visits v
        JOIN reviews r ON r.visit_id = v.visit_id
        JOIN ratings rt ON rt.review_id = r.review_id
        WHERE v.place_id = p_place_id
        GROUP BY r.review_id
    ) AS review_scores;

    RETURN v_score;
END;
$$;


--
-- TOC entry 256 (class 1255 OID 16618)
-- Name: get_user_statistics(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_user_statistics(p_user_id integer) RETURNS TABLE(visited_countries bigint, visited_cities bigint, visited_landmarks bigint, total_reviews bigint, total_favorites bigint, total_wishlist bigint)
    LANGUAGE plpgsql
    AS $$
BEGIN
    RETURN QUERY
    SELECT
        COUNT(*) FILTER (WHERE p.place_type = 'country'),
        COUNT(*) FILTER (WHERE p.place_type = 'city'),
        COUNT(*) FILTER (WHERE p.place_type = 'landmark'),

        (SELECT COUNT(*)
         FROM reviews r
         JOIN visits rv ON r.visit_id = rv.visit_id
         WHERE rv.user_id = p_user_id),

        (SELECT COUNT(*)
         FROM favorites f
         WHERE f.user_id = p_user_id),

        (SELECT COUNT(*)
         FROM wishlist w
         WHERE w.user_id = p_user_id)

    FROM visits v
    JOIN places p ON v.place_id = p.place_id
    WHERE v.user_id = p_user_id;
END;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- TOC entry 224 (class 1259 OID 16444)
-- Name: cities; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.cities (
    place_id integer NOT NULL,
    country_id integer NOT NULL,
    is_capital boolean DEFAULT false NOT NULL
);


--
-- TOC entry 218 (class 1259 OID 16391)
-- Name: continents; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.continents (
    continent_id integer NOT NULL,
    name character varying(50) NOT NULL
);


--
-- TOC entry 217 (class 1259 OID 16390)
-- Name: continents_continent_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.continents ALTER COLUMN continent_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.continents_continent_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 223 (class 1259 OID 16427)
-- Name: countries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.countries (
    place_id integer NOT NULL,
    continent_id integer NOT NULL,
    iso_code character(2) NOT NULL
);


--
-- TOC entry 238 (class 1259 OID 16577)
-- Name: favorites; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.favorites (
    user_id integer NOT NULL,
    place_id integer NOT NULL,
    added_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- TOC entry 226 (class 1259 OID 16461)
-- Name: landmark_types; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.landmark_types (
    type_id integer NOT NULL,
    name character varying(50) NOT NULL
);


--
-- TOC entry 225 (class 1259 OID 16460)
-- Name: landmark_types_type_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.landmark_types ALTER COLUMN type_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.landmark_types_type_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 227 (class 1259 OID 16468)
-- Name: landmarks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.landmarks (
    place_id integer NOT NULL,
    city_id integer NOT NULL,
    type_id integer NOT NULL
);


--
-- TOC entry 222 (class 1259 OID 16413)
-- Name: places; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.places (
    place_id integer NOT NULL,
    name character varying(150) NOT NULL,
    place_type character varying(10) NOT NULL,
    description text,
    created_by integer,
    is_approved boolean DEFAULT false NOT NULL,
    latitude double precision,
    longitude double precision,
    wikidata_id character varying(30),
    image_source text,
    image_author text,
    image_license text,
    image_license_url text,
    CONSTRAINT chk_latitude CHECK (((latitude >= ('-90'::integer)::double precision) AND (latitude <= (90)::double precision))),
    CONSTRAINT chk_longitude CHECK (((longitude >= ('-180'::integer)::double precision) AND (longitude <= (180)::double precision))),
    CONSTRAINT places_place_type_check CHECK (((place_type)::text = ANY ((ARRAY['country'::character varying, 'city'::character varying, 'landmark'::character varying])::text[])))
);


--
-- TOC entry 221 (class 1259 OID 16412)
-- Name: places_place_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.places ALTER COLUMN place_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.places_place_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 237 (class 1259 OID 16565)
-- Name: profiles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.profiles (
    user_id integer NOT NULL,
    display_name character varying(100) NOT NULL,
    bio character varying(500)
);


--
-- TOC entry 235 (class 1259 OID 16541)
-- Name: rating_criteria; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.rating_criteria (
    criterion_id integer NOT NULL,
    name character varying(50) NOT NULL,
    category character varying(20) NOT NULL,
    CONSTRAINT rating_criteria_category_check CHECK (((category)::text = ANY ((ARRAY['geographic'::character varying, 'landmark'::character varying, 'common'::character varying])::text[])))
);


--
-- TOC entry 234 (class 1259 OID 16540)
-- Name: rating_criteria_criterion_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.rating_criteria ALTER COLUMN criterion_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.rating_criteria_criterion_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 236 (class 1259 OID 16549)
-- Name: ratings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ratings (
    review_id integer NOT NULL,
    criterion_id integer NOT NULL,
    score numeric(3,1) NOT NULL,
    CONSTRAINT ratings_score_check CHECK (((score >= (0)::numeric) AND (score <= (10)::numeric)))
);


--
-- TOC entry 233 (class 1259 OID 16524)
-- Name: reviews; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.reviews (
    review_id integer NOT NULL,
    visit_id integer NOT NULL,
    comment character varying(1000),
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- TOC entry 232 (class 1259 OID 16523)
-- Name: reviews_review_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.reviews ALTER COLUMN review_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.reviews_review_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 220 (class 1259 OID 16399)
-- Name: users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.users (
    user_id integer NOT NULL,
    username character varying(30) NOT NULL,
    email character varying(255) NOT NULL,
    password_hash text NOT NULL,
    is_admin boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- TOC entry 219 (class 1259 OID 16398)
-- Name: users_user_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.users ALTER COLUMN user_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.users_user_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 229 (class 1259 OID 16489)
-- Name: visit_purposes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.visit_purposes (
    purpose_id integer NOT NULL,
    name character varying(50) NOT NULL
);


--
-- TOC entry 228 (class 1259 OID 16488)
-- Name: visit_purposes_purpose_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.visit_purposes ALTER COLUMN purpose_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.visit_purposes_purpose_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 231 (class 1259 OID 16497)
-- Name: visits; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.visits (
    visit_id integer NOT NULL,
    user_id integer NOT NULL,
    place_id integer NOT NULL,
    purpose_id integer,
    first_visit_date date NOT NULL,
    last_visit_date date NOT NULL,
    notes text,
    is_automatic boolean DEFAULT false NOT NULL,
    CONSTRAINT visits_check CHECK ((last_visit_date >= first_visit_date))
);


--
-- TOC entry 230 (class 1259 OID 16496)
-- Name: visits_visit_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.visits ALTER COLUMN visit_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.visits_visit_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 239 (class 1259 OID 16593)
-- Name: wishlist; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.wishlist (
    user_id integer NOT NULL,
    place_id integer NOT NULL,
    added_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- TOC entry 5052 (class 0 OID 16444)
-- Dependencies: 224
-- Data for Name: cities; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.cities (place_id, country_id, is_capital) FROM stdin;
62	1	f
61	1	f
60	1	f
59	1	f
58	1	f
57	1	f
56	1	f
55	1	f
54	1	f
53	1	f
52	1	f
51	1	f
50	1	f
49	1	f
48	1	f
47	1	f
46	1	f
45	1	f
44	1	f
43	1	f
42	1	f
41	1	t
88	6	f
87	6	f
86	6	f
85	6	f
84	6	f
83	6	t
82	5	f
81	5	f
80	5	f
79	5	f
78	5	t
77	4	f
76	4	f
75	4	f
74	4	f
73	4	t
72	3	f
71	3	f
70	3	f
69	3	t
68	2	f
67	2	f
66	2	f
65	2	f
64	2	f
63	2	t
141	8	f
140	8	f
139	8	t
138	7	f
137	7	f
136	7	f
135	7	t
162	11	f
161	11	f
160	11	f
159	11	t
178	9	f
177	9	f
176	9	f
175	9	f
174	9	f
173	9	f
172	9	t
190	10	f
189	10	f
188	10	f
187	10	t
204	12	f
203	12	f
202	12	f
201	12	f
200	12	t
124	35	f
123	35	f
122	35	t
121	31	f
120	31	f
119	31	t
118	22	f
117	22	f
116	22	t
115	21	f
114	21	f
113	21	f
112	21	f
111	21	f
110	21	t
109	20	f
108	20	f
107	20	t
106	19	f
105	19	f
104	19	t
103	18	f
102	18	t
101	17	f
100	17	f
99	17	t
98	16	f
97	16	t
96	15	t
95	14	f
94	14	f
93	14	t
92	13	f
91	13	f
90	13	f
89	13	t
148	34	f
147	34	f
146	34	f
145	34	f
144	34	t
155	33	f
154	33	f
153	33	t
152	32	f
151	32	f
150	32	f
149	32	t
134	25	f
133	25	t
132	24	f
131	24	f
130	24	f
129	24	t
128	23	f
127	23	f
126	23	f
125	23	t
171	27	f
170	27	f
169	27	f
168	27	t
167	26	f
166	26	f
165	26	t
164	26	t
163	26	t
186	30	f
185	30	f
184	30	t
196	29	f
195	29	f
194	29	t
193	28	f
192	28	f
191	28	t
143	40	f
142	40	t
158	36	f
157	36	f
156	36	t
183	37	f
182	37	f
181	37	f
180	37	f
179	37	t
199	38	f
198	38	f
197	38	t
206	39	f
205	39	t
220	1	f
208	1	f
207	1	f
213	6	f
211	4	f
210	3	f
209	2	f
217	7	f
219	9	f
212	10	f
215	21	f
214	20	f
218	34	f
216	25	f
\.


--
-- TOC entry 5046 (class 0 OID 16391)
-- Dependencies: 218
-- Data for Name: continents; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.continents (continent_id, name) FROM stdin;
1	Avrupa
2	Asya
3	Afrika
4	Kuzey Amerika
5	Güney Amerika
6	Okyanusya
7	Antarktika
\.


--
-- TOC entry 5051 (class 0 OID 16427)
-- Dependencies: 223
-- Data for Name: countries; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.countries (place_id, continent_id, iso_code) FROM stdin;
1	1	TR
6	1	GB
5	1	ES
4	1	IT
3	1	FR
2	1	DE
8	2	KR
7	2	JP
11	3	EG
9	4	US
10	5	BR
12	6	AU
35	1	IE
31	1	GE
22	1	AZ
21	1	RU
20	1	GR
19	1	PL
18	1	CZ
17	1	AT
16	1	HU
15	1	LU
14	1	BE
13	1	NL
34	2	CN
33	2	PK
32	2	IN
25	2	KZ
24	2	IR
23	2	XC
27	3	MA
26	3	ZA
30	4	MX
29	5	CO
28	5	BO
40	2	KP
36	2	PS
37	4	CA
38	5	AR
39	6	NZ
\.


--
-- TOC entry 5066 (class 0 OID 16577)
-- Dependencies: 238
-- Data for Name: favorites; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.favorites (user_id, place_id, added_at) FROM stdin;
1	222	2026-12-06 21:02:06.306398+03
1	79	2026-12-06 21:02:06.306398+03
1	45	2026-12-06 21:02:06.306398+03
2	79	2026-12-06 21:02:06.306398+03
2	73	2026-12-06 21:02:06.306398+03
3	63	2026-12-06 21:02:06.306398+03
3	42	2026-12-06 21:02:06.306398+03
\.


--
-- TOC entry 5054 (class 0 OID 16461)
-- Dependencies: 226
-- Data for Name: landmark_types; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.landmark_types (type_id, name) FROM stdin;
1	Müze
2	Saray
3	Kale
4	Anıt
5	Tarihî Yapı
6	Dinî Yapı
7	Park ve Bahçe
8	Doğal Alan
9	Meydan
10	Kule
11	Köprü
12	Antik Kent
13	Diğer
\.


--
-- TOC entry 5055 (class 0 OID 16468)
-- Dependencies: 227
-- Data for Name: landmarks; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.landmarks (place_id, city_id, type_id) FROM stdin;
322	194	1
286	111	1
271	89	1
272	89	1
269	83	1
264	78	1
252	69	1
244	54	1
240	53	1
245	51	1
300	144	2
298	139	2
278	99	2
268	83	2
265	82	2
223	42	2
319	184	3
291	126	3
290	122	3
289	119	3
287	116	3
284	110	3
282	105	3
281	102	3
277	97	3
270	85	3
236	49	3
233	45	3
228	41	3
323	197	4
320	188	4
314	173	4
310	159	4
304	152	4
305	149	4
273	93	4
257	73	4
254	69	4
246	63	4
227	41	4
324	201	5
315	173	5
309	159	5
302	148	5
301	144	5
276	97	5
275	96	5
263	79	5
255	73	5
250	68	5
247	63	5
237	49	5
234	46	5
224	42	5
313	169	6
311	161	6
307	156	6
308	156	6
306	155	6
297	136	6
296	135	6
285	110	6
279	99	6
261	79	6
260	74	6
256	73	6
253	69	6
248	67	6
238	50	6
243	47	6
221	42	6
226	42	6
316	173	7
262	79	7
321	192	8
312	164	8
239	50	8
235	46	8
232	45	8
231	44	8
293	130	9
274	93	9
249	64	9
258	211	10
325	206	10
318	180	10
303	145	10
299	142	10
295	135	10
294	133	10
288	116	10
266	83	10
251	69	10
230	43	10
222	42	10
225	42	10
317	177	11
280	102	11
267	83	11
259	75	11
292	127	12
283	107	12
241	53	12
242	52	12
229	43	12
329	44	1
328	44	5
330	44	8
326	44	8
327	44	11
\.


--
-- TOC entry 5050 (class 0 OID 16413)
-- Dependencies: 222
-- Data for Name: places; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.places (place_id, name, place_type, description, created_by, is_approved, latitude, longitude, wikidata_id, image_source, image_author, image_license, image_license_url) FROM stdin;
8	Güney Kore	country	\N	\N	t	36	128	Q884	https://commons.wikimedia.org/wiki/File:Seoul_(175734251).jpeg	Joon Kyu Park	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
251	Eyfel Kulesi	landmark	\N	\N	t	48.858296	2.294479	Q243	https://commons.wikimedia.org/wiki/File:Tour_Eiffel_Wikimedia_Commons.jpg	Benh LIEU SONG	Public domain	
11	Mısır	country	\N	\N	t	27	29	Q79	https://commons.wikimedia.org/wiki/File:All_Gizah_Pyramids.jpg	Ricardo Liberato	CC BY-SA 2.0	https://creativecommons.org/licenses/by-sa/2.0
95	Anvers	city	\N	\N	t	51.221111111111114	4.3997222222222225	Q12892	https://commons.wikimedia.org/wiki/File:Amberes;_vistas_MAS_2.jpg	LBM1948	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
16	Macaristan	country	\N	\N	t	47	19	Q28	https://commons.wikimedia.org/wiki/File:20190502_Widok_na_Budapeszt_z_G%C3%B3ry_Gellerta_1651_2150_DxO.jpg	Jakub Hałun	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
21	Rusya	country	\N	\N	t	66.41666666666667	94.25	Q159	https://commons.wikimedia.org/wiki/File:Russia_87.74494E_66.20034N.jpg		Public domain	
30	Meksika	country	\N	\N	t	23	-102	Q96	https://commons.wikimedia.org/wiki/File:States_of_Mexico.svg		CC BY-SA 2.5	https://creativecommons.org/licenses/by-sa/2.5
35	İrlanda	country	\N	\N	t	53	-8	Q27	https://commons.wikimedia.org/wiki/File:000_Irlanda_harta.PNG	Modified from Image:Ei-map.png by User:Hipi Zhdripi.	Public domain	
38	Arjantin	country	\N	\N	t	-34	-64	Q414	https://commons.wikimedia.org/wiki/File:Flag_of_Argentina.svg	Manuel Belgrano	Public domain	
44	Sakarya	city	\N	\N	t	40.697222222222	30.456666666667	Q83069	https://commons.wikimedia.org/wiki/File:Sakarya_districts.png	No machine-readable author provided. Rarelibra assumed (based on copyright claims).	Public domain	
49	Erzurum	city	\N	\N	t	40.063055555556	41.566944444444	Q376797	https://commons.wikimedia.org/wiki/File:Erzurum_location_districts.png	Batuhan duz	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
52	Çanakkale	city	\N	\N	t	40.15	26.4	Q199712	https://commons.wikimedia.org/wiki/File:Havadan_cnk.jpg	Myamya	Public domain	
58	Sinop	city	\N	\N	t	41.60916666666667	34.901944444444446	Q134413	https://commons.wikimedia.org/wiki/File:Sinop_districts.png	No machine-readable author provided. Rarelibra assumed (based on copyright claims).	Public domain	
65	Hamburg	city	\N	\N	t	53.55	10	Q1055	https://commons.wikimedia.org/wiki/File:Hamburg_view_St._Nikolai.jpg	kallerna	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
70	Lyon	city	\N	\N	t	45.7675	4.835	Q456	https://commons.wikimedia.org/wiki/File:01._Panorama_de_Lyon_pris_depuis_le_toit_de_la_Basilique_de_Fourvi%C3%A8re.jpg	Otourly	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
76	Floransa	city	\N	\N	t	43.77306	11.25611111	Q2707802	https://commons.wikimedia.org/wiki/File:Ponte_Vecchio_001.jpg	Amada44	CC BY 3.0	https://creativecommons.org/licenses/by/3.0
81	Valensiya	city	\N	\N	t	39.477222222222224	-0.3766666666666667	Q54939	https://commons.wikimedia.org/wiki/File:Vistas_de_la_zona_del_campillo_desde_Gestalgar.jpg	Khan.gesta	CC BY 4.0	https://creativecommons.org/licenses/by/4.0
86	Liverpool	city	\N	\N	t	53.407222222222224	-2.9916666666666667	Q24826	https://commons.wikimedia.org/wiki/File:Liverpool_Montage.jpg	Daviessimo	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
90	Rotterdam	city	\N	\N	t	51.92	4.48	Q34370	https://commons.wikimedia.org/wiki/File:Rotterdam1.JPG		CC BY-SA 2.0	https://creativecommons.org/licenses/by-sa/2.0
99	Viyana	city	\N	\N	t	48.208333333333336	16.3725	Q1741	https://commons.wikimedia.org/wiki/File:Wien_katedra_sw_Szczepana_widok_z_wiezy_6.jpg	Andrzej Otrębski	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
102	Prag	city	\N	\N	t	50.0875	14.421388888888888	Q1085	https://commons.wikimedia.org/wiki/File:Pet%C5%99%C3%ADn_Tower_View_IMG_3020.JPG	Deror_avi	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
107	Atina	city	\N	\N	t	37.98416666666667	23.728055555555557	Q1524	https://commons.wikimedia.org/wiki/File:Akropolis_2015.jpg	Thomas Wolf, www.foto-tw.de	CC BY-SA 3.0 de	https://creativecommons.org/licenses/by-sa/3.0/de/deed.en
116	Bakü	city	\N	\N	t	40.366655555556	49.835183333333	Q9248	https://commons.wikimedia.org/wiki/File:Baku_004_1953c.jpg	Ludvig14	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
120	Batum	city	\N	\N	t	41.645833333333	41.641666666667	Q25475	https://commons.wikimedia.org/wiki/File:Batumi_Georgia_2012.jpg	Jason Rosenberg	CC BY-SA 2.0	https://creativecommons.org/licenses/by-sa/2.0
123	Cork	city	\N	\N	t	51.9	-8.4730555555556	Q36647	https://commons.wikimedia.org/wiki/File:Centre,_Cork,_Ireland_-_panoramio_(5).jpg	K.ristof	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
133	Astana	city	\N	\N	t	51.133333333333	71.433333333333	Q1520	https://commons.wikimedia.org/wiki/File:Trip_to_Astana_(2015-10-24)_01.jpg	Денис Гришкин	CC BY 4.0	https://creativecommons.org/licenses/by/4.0
138	Hiroşima	city	\N	\N	t	34.39138888888889	132.45194444444445	Q34664	https://commons.wikimedia.org/wiki/File:Atomic_Bomb_Dome_and_Motoyaso_River,_Hiroshima,_Northwest_view_20190417_1.jpg	DXR	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
144	Pekin	city	\N	\N	t	39.90403	116.407526	Q956	https://commons.wikimedia.org/wiki/File:Skyline_of_Beijing_CBD_with_B-5906_approaching_(20211016171955).jpg	N509FZ	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
149	Yeni Delhi	city	\N	\N	t	28.613888888888887	77.2088888888889	Q987	https://commons.wikimedia.org/wiki/File:India_Gate_Legendary_Saga_Of_Supreme_Sacrifice.jpg	Navonildutta4	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
154	Karaçi	city	\N	\N	t	24.86	67.01	Q8660	https://commons.wikimedia.org/wiki/File:Karachi_from_above.jpg	Bilalhassan88	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
160	İskenderiye	city	\N	\N	t	31.1975	29.8925	Q87	https://commons.wikimedia.org/wiki/File:AlexandriaSkyline.jpg	ASaber91	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
25	Kazakistan	country	\N	\N	t	48	68	Q232	\N	\N	\N	\N
31	Gürcistan	country	\N	\N	t	42	44	Q230	\N	\N	\N	\N
126	Girne	city	\N	\N	t	35.340277777778	33.319166666667	Q206760	\N	\N	\N	\N
127	Gazimağusa	city	\N	\N	t	35.116666666667	33.95	Q193190	\N	\N	\N	\N
282	Wawel Kalesi	landmark	\N	\N	t	50.0544	19.9366	Q18820	https://commons.wikimedia.org/wiki/File:Wawel_on_Wisla.JPG	Stanislau 93	CC BY-SA 3.0 pl	https://creativecommons.org/licenses/by-sa/3.0/pl/deed.en
291	Girne Kalesi	landmark	\N	\N	t	35.34161	33.32236	Q1408931	https://commons.wikimedia.org/wiki/File:Kyrenia_Castle_aerial_view,_Turkish_Republic_of_North_Cyprus_6.png	Nikolaos Sakellaris	CC BY 3.0	https://creativecommons.org/licenses/by/3.0
174	Los Angeles	city	\N	\N	t	34.05223	-118.24368	Q65	https://commons.wikimedia.org/wiki/File:Los_Angeles_with_Mount_Baldy.jpg	Alek Leckszas	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
299	Juche Kulesi	landmark	\N	\N	t	39.017591666667	125.76361388889	Q321697	https://commons.wikimedia.org/wiki/File:Juche-Tower-2014.jpg	Bjørn Christian Tørrissen	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
179	Ottawa	city	\N	\N	t	45.424722222222	-75.695	Q1930	https://commons.wikimedia.org/wiki/File:Ottawa_Montage_2020.jpg	Allice Hunter	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
280	Karl Köprüsü	landmark	\N	\N	t	50.086388888889	14.411944444444	Q204871	\N	\N	\N	\N
167	Durban	city	\N	\N	t	-29.858333333333	31.025	Q5468	https://commons.wikimedia.org/wiki/File:Durban_-_panoramio_-_---%3DXEON%3D---.jpg	---=XEON=---	CC BY 3.0	https://creativecommons.org/licenses/by/3.0
184	Meksiko	city	\N	\N	t	19.353773	-99.13589	Q1489	https://commons.wikimedia.org/wiki/File:Sobrevuelos_CDMX_HJ2A5091_(40386338731).jpg	Gobierno CDMX	CC0	http://creativecommons.org/publicdomain/zero/1.0/deed.en
188	Rio de Janeiro	city	\N	\N	t	-22.91111111111111	-43.205555555555556	Q8678	https://commons.wikimedia.org/wiki/File:Cidade_Maravilhosa.jpg	Rafael Rabello de Barros	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
287	Kız Kalesi	landmark	\N	\N	t	39.184755	47.037659	Q12844652	\N	\N	\N	\N
168	Rabat	city	\N	\N	t	34.02111111111111	-6.841388888888889	Q3551	https://commons.wikimedia.org/wiki/File:Kasbah_des_Oudaias_P1060356.JPG	Pline	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
193	Santa Cruz	city	\N	\N	t	-17.789166666667	-63.1975	Q170688	https://commons.wikimedia.org/wiki/File:Northern_Skyline_Santa_Cruz.jpg	Rodolfo Barriga	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
198	Córdoba	city	\N	\N	t	-31.416666666667	-64.183333333333	Q44210	https://commons.wikimedia.org/wiki/File:Montaje_CBA_9.jpg	Alakasam	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
204	Brisbane	city	\N	\N	t	-27.467777777778	153.02777777778	Q34932	https://commons.wikimedia.org/wiki/File:Skyline_of_Brisbane_from_Kangaroo_Point_Cliffs_Park,_Nov_2020,_05.jpg	Chris Olszewski	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
209	Heidelberg	city	\N	\N	t	49.4093582	8.694724	Q2966	https://commons.wikimedia.org/wiki/File:Heidelberg_corr.jpg	Miholz	CC BY-SA 3.0	http://creativecommons.org/licenses/by-sa/3.0/
214	Rodos	city	\N	\N	t	36.433333333333	28.216666666667	Q188731	https://commons.wikimedia.org/wiki/File:Medieval_City_of_Rhodes_03.jpg	Bernard Gagnon	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
221	Ayasofya	landmark	\N	\N	t	41.00833333333333	28.98	Q12506	https://commons.wikimedia.org/wiki/File:Hagia_Sophia_Mars_2013.jpg	Arild Vågen	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
228	Ankara Kalesi	landmark	\N	\N	t	39.94166667	32.865	Q206225	https://commons.wikimedia.org/wiki/File:Ankara_Castle.jpg	Bernard Gagnon	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
233	Bodrum Kalesi	landmark	\N	\N	t	37.031666666667	27.429444444444	Q1113602	https://commons.wikimedia.org/wiki/File:Bodrum_Castle_(2017).jpg	Serhio Magpie	CC BY 4.0	https://creativecommons.org/licenses/by/4.0
239	Uzungöl	landmark	\N	\N	t	40.61929	40.29486	Q1095336	https://commons.wikimedia.org/wiki/File:Uzung%C3%B6l_lake_and_town.jpg	İhsan Deniz Kılıçoğlu	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
242	Truva Antik Kenti	landmark	\N	\N	t	39.9575	26.238888888889	Q22647	https://commons.wikimedia.org/wiki/File:Troy1.jpg		CC BY-SA 3.0	http://creativecommons.org/licenses/by-sa/3.0/
245	Zeugma Mozaik Müzesi	landmark	\N	\N	t	37.074881	37.386158	Q196982	https://commons.wikimedia.org/wiki/File:Zeugma_museum.jpg	atomsaskal	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
252	Louvre Müzesi	landmark	\N	\N	t	48.861111111111114	2.3358333333333334	Q19675	https://commons.wikimedia.org/wiki/File:Cour_Napol%C3%A9on_at_night_-_Louvre.jpg	Benh LIEU SONG	CC BY 2.5	https://creativecommons.org/licenses/by/2.5
256	Pantheon	landmark	\N	\N	t	41.89861111111111	12.476944444444445	Q99309	https://commons.wikimedia.org/wiki/File:Pantheon_(Rome)_-_Right_side_and_front.jpg	NikonZ7II	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
262	Park Güell	landmark	\N	\N	t	41.41361111111111	2.1527777777777777	Q212867	https://commons.wikimedia.org/wiki/File:Reptil_Parc_Guell_Barcelona.jpg	Baikonur	CC BY-SA 3.0	http://creativecommons.org/licenses/by-sa/3.0/
269	British Museum	landmark	\N	\N	t	51.519444444444446	-0.12694444444444444	Q6373	https://commons.wikimedia.org/wiki/File:British_Museum_from_NE_2_(cropped).JPG	Ham	CC BY-SA 3.0	http://creativecommons.org/licenses/by-sa/3.0/
272	Anne Frank Evi	landmark	\N	\N	t	52.3751472	4.8840398	Q165366	https://commons.wikimedia.org/wiki/File:Amsterdam_(Paises_Bajos)_(15316045410).jpg	Jose A.	CC BY 2.0	https://creativecommons.org/licenses/by/2.0
260	Milano Katedrali	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
265	El Hamra Sarayı	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
275	Bock Kazamatları	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
276	Parlamento Binası	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
277	Buda Kalesi	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
279	Aziz Stefan Katedrali	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
288	Alev Kuleleri	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
289	Narikala Kalesi	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
292	Salamis Antik Kenti	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
294	Bayterek Kulesi	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
296	Sensō-ji Tapınağı	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
298	Gyeongbokgung Sarayı	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
303	Oriental Pearl Kulesi	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
216	Semey	city	\N	\N	t	50.411111111111	80.2275	Q61944	\N	\N	\N	\N
225	Kız Kulesi	landmark	\N	\N	t	41.02111111	29.00416667	Q848397	\N	\N	\N	\N
231	Sapanca Gölü	landmark	\N	\N	t	40.716666666667	30.25	Q868012	\N	\N	\N	\N
250	Zollverein	landmark	\N	\N	t	51.48881	7.04783	Q54803602	\N	\N	\N	\N
305	Hindistan Kapısı	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
175	Miami	city	\N	\N	t	25.774166666666666	-80.19361111111111	Q8652	https://commons.wikimedia.org/wiki/File:Downtown_Miami_aerial_2008.jpg	Marc Averette	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
307	Kubbetü's-Sahra	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
315	Empire State Binası	landmark	\N	\N	t	40.748333333333335	-73.98555555555555	Q9188	https://commons.wikimedia.org/wiki/File:Empire_State_Building_(aerial_view).jpg	Sam Valadi	Public domain	
310	Büyük Sfenks	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
312	Masa Dağı	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
318	CN Tower	landmark	\N	\N	t	43.642752777778	-79.387147222222	Q134883	https://commons.wikimedia.org/wiki/File:CN_Tower_from_Puente_de_Luz,_Toronto,_Ontario,_2025-08-25_01.jpg	Chris Woodrich	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
326	Acarlar Longozu	landmark	\N	\N	t	41.1260474	30.459423	Q6074850	https://commons.wikimedia.org/wiki/File:Acarlar_longozu_temmuz2016.jpg	Kabacaly	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
321	Ay Vadisi	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
322	Altın Müzesi	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
323	Obelisk	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
328	Taraklı Tarihî Evleri	landmark	\N	\N	t	\N	\N	\N	\N	\N	\N	\N
1	Türkiye	country	\N	\N	t	39	36	Q43	https://commons.wikimedia.org/wiki/File:Historical_peninsula_and_modern_skyline_of_Istanbul.jpg	Hunanuk	CC0	http://creativecommons.org/publicdomain/zero/1.0/deed.en
13	Hollanda	country	\N	\N	t	52.366666666667	4.8833333333333	Q29999	\N	\N	\N	\N
29	Kolombiya	country	\N	\N	t	4	-73.25	Q739	\N	\N	\N	\N
89	Amsterdam	city	\N	\N	t	52.36666666666667	4.883333333333333	Q727	\N	\N	\N	\N
92	Utrecht	city	\N	\N	t	52.103333333333	5.1791666666667	Q776	\N	\N	\N	\N
98	Debrecen	city	\N	\N	t	47.52706	21.66869	Q903107	\N	\N	\N	\N
125	Lefkoşa	city	\N	\N	t	35.19	33.36361111111111	Q2762100	\N	\N	\N	\N
329	Sakarya Müzesi	landmark	\N	\N	t	40.773888888889	30.401666666667	Q28136525	\N	\N	\N	\N
330	Poyrazlar Gölü	landmark	\N	\N	t	40.83889	30.46684	Q20474791	\N	\N	\N	\N
15	Lüksemburg	country	\N	\N	t	49.77	6.13	Q32	https://commons.wikimedia.org/wiki/File:Greinskapell,_Luxembourg_City_6.JPG	Aidaverri	CC BY-SA 3.0 lu	https://creativecommons.org/licenses/by-sa/3.0/lu/deed.en
20	Yunanistan	country	\N	\N	t	38.5	23	Q41	https://commons.wikimedia.org/wiki/File:The_Acropolis_and_Mount_Hymettus_from_Philopappos_Hill_on_July_18,_2019.jpg	George E. Koronaios	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
32	Hindistan	country	\N	\N	t	22.8	83	Q668	https://commons.wikimedia.org/wiki/File:India-locator-map-blank.svg		CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
36	Filistin	country	\N	\N	t	32	35.25	Q219060	https://commons.wikimedia.org/wiki/File:Palestine_-_20190204-DSC_0007.jpg	Ilya Varlamov	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
41	Ankara	city	\N	\N	t	39.93576	32.83869	Q3640	https://commons.wikimedia.org/wiki/File:Ankara_(16290014657).jpg	Jorge Franganillo from Barcelona, Spain	CC BY 2.0	https://creativecommons.org/licenses/by/2.0
48	Eskişehir	city	\N	\N	t	39.6825	31.0725	Q483053	https://commons.wikimedia.org/wiki/File:Eski%C5%9Fehir_(tr).svg		Public domain	
53	Nevşehir	city	\N	\N	t	38.625	34.712222222222	Q206879	https://commons.wikimedia.org/wiki/File:Nevsehirpanorama.jpg	NuriCanY	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
60	Van	city	\N	\N	t	38.50111111111111	43.37305555555555	Q80550	https://commons.wikimedia.org/wiki/File:Wan,_%D5%8E%D5%A1%D5%B6.JPG	Myararat83	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
66	Frankfurt	city	\N	\N	t	50.11055555555556	8.682222222222222	Q1794	https://commons.wikimedia.org/wiki/File:Blick_vom_Kaiserdom_%C3%BCber_Frankfurt_zur_Skyline.jpg	Jörg Braukmann	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
75	Venedik	city	\N	\N	t	45.439722222222	12.331944444444	Q641	https://commons.wikimedia.org/wiki/File:Venizi_-_lanscape_from_San_Giorgio_Maggiore.jpg	Pierbou	CC BY 3.0	https://creativecommons.org/licenses/by/3.0
80	Sevilla	city	\N	\N	t	37.38861111111111	-5.995	Q8717	https://commons.wikimedia.org/wiki/File:Sevilla_Luft_120308.JPG	El-mejor	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
87	Cardiff	city	\N	\N	t	51.48166666666667	-3.1791666666666667	Q10690	https://commons.wikimedia.org/wiki/File:Cardiffmontage3.jpg	MichiganCharms	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
105	Kraków	city	\N	\N	t	50.061388888889	19.937222222222	Q31487	https://commons.wikimedia.org/wiki/File:Zamek_Kr%C3%B3lewski_na_Wawelu_(1).jpg	XEvansGambitx	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
110	Moskova	city	\N	\N	t	55.75055555555556	37.6175	Q649	https://commons.wikimedia.org/wiki/File:Saint_Basil%27s_Cathedral_and_the_Red_Square.jpg	U.S. Department of State	Public domain	
117	Gence	city	\N	\N	t	40.682777777778	46.360555555556	Q131290	https://commons.wikimedia.org/wiki/File:Montage_of_Ganja_2019.jpg	Sefer azeri	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
124	Galway	city	\N	\N	t	53.2719	-9.0488	Q129610	https://commons.wikimedia.org/wiki/File:Galwaycitycollage.jpg	This is a collage of free images in Wikimedia Commons.	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
132	Tebriz	city	\N	\N	t	38.07388888888889	46.29611111111111	Q80053	https://commons.wikimedia.org/wiki/File:Panorama_of_Tabriz.jpg	Hoseinb007	Public domain	
137	Osaka	city	\N	\N	t	34.69375	135.5021111111111	Q35765	https://commons.wikimedia.org/wiki/File:Osaka_montage.jpg	Kyoww	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
143	Kaesong	city	\N	\N	t	37.971666666666664	126.55277777777778	Q109079	https://commons.wikimedia.org/wiki/File:Kaesong_in_2018.jpg	Christophe95	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
153	İslamabad	city	\N	\N	t	33.698888888889	73.036944444444	Q1362	https://commons.wikimedia.org/wiki/File:King_Faisal_Mosque.jpg	Tahsin Shah	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
157	Ramallah	city	\N	\N	t	31.896944444444	35.201666666667	Q158119	https://commons.wikimedia.org/wiki/File:Ramallah_2024.jpg	أمين	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
161	Luksor	city	\N	\N	t	25.696666666666665	32.644444444444446	Q130514	https://commons.wikimedia.org/wiki/File:LuxorHotelsIbnWalidSt.jpg	Roland Unger	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
166	Johannesburg	city	\N	\N	t	-26.204361111111	28.041638888889	Q34647	https://commons.wikimedia.org/wiki/File:Johannesburg_CBD.jpg	Evan Bench	CC BY 2.0	https://creativecommons.org/licenses/by/2.0
176	Chicago	city	\N	\N	t	41.88194444444444	-87.62777777777778	Q1297	\N	\N	\N	\N
203	Perth	city	\N	\N	t	-31.8167	116	Q7170844	\N	\N	\N	\N
205	Wellington	city	\N	\N	t	-41.288888888889	174.77722222222	Q23661	\N	\N	\N	\N
222	Galata Kulesi	landmark	\N	\N	t	41.02563232486636	28.974153190722507	Q91274	\N	\N	\N	\N
227	Anıtkabir	landmark	\N	\N	t	39.925	32.83694444444444	Q615404	\N	\N	\N	\N
2	Almanya	country	\N	\N	t	51	10	Q183	https://commons.wikimedia.org/wiki/File:Aerial_view_of_Berlin_(32881394137).jpg	dronepicr	CC BY 2.0	https://creativecommons.org/licenses/by/2.0
3	Fransa	country	\N	\N	t	47	2	Q142	https://commons.wikimedia.org/wiki/File:Paris_from_the_Arc_de_Triomphe,_17_October_2019.jpg	Pierre Blaché from Paris, France	CC0	http://creativecommons.org/publicdomain/zero/1.0/deed.en
4	İtalya	country	\N	\N	t	42.5	12.5	Q38	https://commons.wikimedia.org/wiki/File:Satellite_image_of_Italy_in_March_2003.jpg	Jacques Descloitres, MODIS Rapid Response Team, NASA/GSFC	Public domain	
5	İspanya	country	\N	\N	t	40.2	-3.5	Q29	https://commons.wikimedia.org/wiki/File:Spain_-_Location_Map_(2013)_-_ESP_-_UNOCHA.svg	UN Office for the Coordination of Humanitarian Affairs (OCHA)	CC BY 3.0	https://creativecommons.org/licenses/by/3.0
6	Birleşik Krallık	country	\N	\N	t	54.6	-2	Q145	https://commons.wikimedia.org/wiki/File:Palace_of_Westminster_from_the_dome_on_Methodist_Central_Hall.jpg	Colin	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
7	Japonya	country	\N	\N	t	35	136	Q17	https://commons.wikimedia.org/wiki/File:Satellite_image_of_Japan_in_May_2003.jpg	Jeff Schmaltz, MODIS Rapid Response Team, NASA/GSFC	Public domain	
9	Amerika Birleşik Devletleri	country	\N	\N	t	39.828175	-98.5795	Q30	https://commons.wikimedia.org/wiki/File:United_States_-_Location_Map_(2013)_-_USA_-_UNOCHA.svg	UN Office for the Coordination of Humanitarian Affairs (OCHA)	CC BY 3.0	https://creativecommons.org/licenses/by/3.0
10	Brezilya	country	\N	\N	t	-14	-53	Q155	https://commons.wikimedia.org/wiki/File:Brazil_topo.jpg	The original uploader was Captain Blood at English Wikipedia.	CC BY-SA 3.0	http://creativecommons.org/licenses/by-sa/3.0/
12	Avustralya	country	\N	\N	t	-25	133	Q408	https://commons.wikimedia.org/wiki/File:Australia_satellite_plane.jpg	Reto Stöckl / NASA Goddard Space Flight Center	Public domain	
14	Belçika	country	\N	\N	t	50.641111111111	4.6680555555556	Q31	https://commons.wikimedia.org/wiki/File:Belgique_-_Bruxelles_-_Grand-Place_-_C%C3%B4t%C3%A9_nord-est.jpg	EmDee	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
18	Çekya	country	\N	\N	t	50	15	Q213	https://commons.wikimedia.org/wiki/File:Czechia_Montage.jpg	derivated collage created by Martin Tauchman	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
19	Polonya	country	\N	\N	t	52	19	Q36	https://commons.wikimedia.org/wiki/File:Poland_topo.jpg	Captain Blood at english Wikipedia	CC BY-SA 3.0	http://creativecommons.org/licenses/by-sa/3.0/
182	Montreal	city	\N	\N	t	45.5033426	-73.5868411	Q340	https://commons.wikimedia.org/wiki/File:Montreal-canada-parc-urban.jpg	https://www.pxfuel.com/	CC0	http://creativecommons.org/publicdomain/zero/1.0/deed.en
189	São Paulo	city	\N	\N	t	-23.550394444444	-46.633947222222	Q174	https://commons.wikimedia.org/wiki/File:Sao_Paulo_Skyline_in_Brazil.jpg	Thomas Hobbs	CC BY-SA 2.0	https://creativecommons.org/licenses/by-sa/2.0
196	Cartagena	city	\N	\N	t	10.423611111111	-75.525277777778	Q657461	https://commons.wikimedia.org/wiki/File:View_of_Cartagena_from_Convento_de_Santa_Cruz_de_la_Popa_01.jpg	Bernard Gagnon	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
210	Strazburg	city	\N	\N	t	48.573333333333	7.7522222222222	Q6602	https://commons.wikimedia.org/wiki/File:Strasburg.jpg	Radek Kucharski	CC BY 2.0	https://creativecommons.org/licenses/by/2.0
217	Nara	city	\N	\N	t	34.685	135.8047777777778	Q169134	https://commons.wikimedia.org/wiki/File:Kasuga-taisha,_chumon-1.jpg	Saigen Jiro	CC0	http://creativecommons.org/publicdomain/zero/1.0/deed.en
232	Ölüdeniz	landmark	\N	\N	t	36.56674	29.14467	Q1344290	https://commons.wikimedia.org/wiki/File:Oludeniz.jpg	Dan Taylor	CC BY 2.0	https://creativecommons.org/licenses/by/2.0
236	Erzurum Kalesi	landmark	\N	\N	t	39.9077	41.2768	Q107330417	https://commons.wikimedia.org/wiki/File:Citadel_of_Erzurum.JPG	Brian Dell	Public domain	
240	Göreme Açık Hava Müzesi	landmark	\N	\N	t	38.6400467	34.84538	Q115453100	https://commons.wikimedia.org/wiki/File:Cappadoce_168.jpg	Viault	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
246	Brandenburg Kapısı	landmark	\N	\N	t	52.516272222222	13.377722222222	Q82425	https://commons.wikimedia.org/wiki/File:Brandenburger_Tor_morgens.jpg	Thomas Wolf, www.foto-tw.de	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
254	Zafer Takı	landmark	\N	\N	t	48.87378	2.29504	Q64436	https://commons.wikimedia.org/wiki/File:Arc_de_Triomphe_-_Ao%C3%BBt_2026.jpg	ZeusUpsistos	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
263	Casa Batlló	landmark	\N	\N	t	41.39158	2.16492	Q461371	https://commons.wikimedia.org/wiki/File:Casa_Batllo_Overview_Barcelona_Spain_cut.jpg	ChristianSchd	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
271	Rijksmuseum	landmark	\N	\N	t	52.36	4.885277777777778	Q190804	https://commons.wikimedia.org/wiki/File:Rijksmuseum_in_Amsterdam.jpg	Marco Almbauer	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
284	Kremlin	landmark	\N	\N	t	55.751666666666665	37.617777777777775	Q133274	https://commons.wikimedia.org/wiki/File:Moscow_05-2012_Kremlin_22.jpg	A.Savin	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
290	Dublin Kalesi	landmark	\N	\N	t	53.343109	-6.267394	Q742767	https://commons.wikimedia.org/wiki/File:Dublin_castle.JPG		Public domain	
300	Yasak Şehir	landmark	\N	\N	t	39.91583333333333	116.39083333333333	Q80290	https://commons.wikimedia.org/wiki/File:Hall_of_Supreme_Harmony_(20241127120000).jpg	N509FZ	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
309	Gize Piramitleri	landmark	\N	\N	t	29.976111	31.132778	Q12508	https://commons.wikimedia.org/wiki/File:Pyramids_of_the_Giza_Necropolis.jpg	KennyOMG	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
319	Chapultepec Kalesi	landmark	\N	\N	t	19.420555555556	-99.181666666667	Q1072510	https://commons.wikimedia.org/wiki/File:Vista_a%C3%A9rea_del_Castillo_de_Chapultepec_7.jpg	Own work	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
327	Justinianus Köprüsü	landmark	\N	\N	t	40.73736	30.37276	Q144629	https://commons.wikimedia.org/wiki/File:Sangarius_Bridge._Drawing_01.jpg	Léon de Laborde	Public domain	
22	Azerbaycan	country	\N	\N	t	40.3	47.7	Q227	https://commons.wikimedia.org/wiki/File:Aj-map.png	United States Central Intelligence Agency	Public domain	
23	KKTC	country	\N	\N	t	35.1825	33.358333333333334	Q1515950	https://commons.wikimedia.org/wiki/File:2022_KKTC_Cumhuriyet_Meclisi.jpg	Basak	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
24	İran	country	\N	\N	t	32	53	Q794	https://commons.wikimedia.org/wiki/File:Iran_-_Location_Map_(2013)_-_IRN_-_UNOCHA.svg	UN Office for the Coordination of Humanitarian Affairs (OCHA)	CC BY 3.0	https://creativecommons.org/licenses/by/3.0
26	Güney Afrika	country	\N	\N	t	-29	24	Q258	https://commons.wikimedia.org/wiki/File:Ciudad_del_Cabo_desde_Cabeza_de_Le%C3%B3n,_Sud%C3%A1frica,_2018-07-22,_DD_34.jpg	Diego Delso	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
27	Fas	country	\N	\N	t	32	-6	Q1028	https://commons.wikimedia.org/wiki/File:Volubilis_Longshot_II.jpg	Subhros	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
33	Pakistan	country	\N	\N	t	30	71	Q843	https://commons.wikimedia.org/wiki/File:Blue_Hour_at_Pakistan_Monument.jpg	Muhammad Ashar	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
34	Çin	country	\N	\N	t	35.844722222222224	103.45194444444445	Q148	https://commons.wikimedia.org/wiki/File:Badaling_China_Great-Wall-of-China-01.jpg	CEphoto, Uwe Aranas	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
37	Kanada	country	\N	\N	t	56	-109	Q16	https://commons.wikimedia.org/wiki/File:NASA_astronaut_Scott_Kelly_took_this_aurora_image_over_Canada_on_Jan._21,_2016_01.jpg	NASA	Public domain	
39	Yeni Zelanda	country	\N	\N	t	-41.2	174	Q664	https://commons.wikimedia.org/wiki/File:New_Zealand_Topography.jpg	NASA/JPL/NIMA	Public domain	
40	Kuzey Kore	country	\N	\N	t	40	127	Q423	https://commons.wikimedia.org/wiki/File:Jinrichengsquare.JPG	Xiehechaotian	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
42	İstanbul	city	\N	\N	t	41.01	28.960277777778	Q406	https://commons.wikimedia.org/wiki/File:Istanbul_Montage_2016.png	AlexTref871, Piotr Matyja, Alexxx1979, Moyan Brenn, Far-gh, İhsan Deniz Kılıçoğlu, Carlos Delgado	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
43	İzmir	city	\N	\N	t	38.418888888889	27.129722222222	Q344490	https://commons.wikimedia.org/wiki/File:Skyscrapers_in_Izmir_-_Turkey.jpg	BerkeKayalarr	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
45	Muğla	city	\N	\N	t	37.030277777778	28.506388888889	Q123934	https://commons.wikimedia.org/wiki/File:Districts_of_Province_Mu%C4%9Fla.png	Entuluve	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
46	Antalya	city	\N	\N	t	37.181666666667	30.933333333333	Q40249	https://commons.wikimedia.org/wiki/File:Antalya_Bight.jpg	Joe Wallace	CC BY-SA 2.0	https://creativecommons.org/licenses/by-sa/2.0
47	Bursa	city	\N	\N	t	40.19133055555555	29.08053888888889	Q40738	https://commons.wikimedia.org/wiki/File:City_of_Bursa.jpg	see above	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
50	Trabzon	city	\N	\N	t	41.005	39.7225	Q45301	https://commons.wikimedia.org/wiki/File:Trabzon,harbour.jpg	Bertramz	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
51	Gaziantep	city	\N	\N	t	37.062777777777775	37.37916666666667	Q93338	https://commons.wikimedia.org/wiki/File:Gaziantepskyline.jpg	Emz12	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
54	Konya	city	\N	\N	t	37.872769444444444	32.49213888888889	Q79857	https://commons.wikimedia.org/wiki/File:City_of_Konya.jpg	MevlanaMuseum.jpg:OgreBot\nCentral Konya.jpg:Quintucket\nKonya, tram No. 107 (01).jpg:Harold\nAziziye Mosque, Konya.JPG:Nedim Ardoğa\n\nA view of Avenue Nalçacı in Konya.jpg:Reality006	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
55	Adana	city	\N	\N	t	36.9863599	35.3252861	Q38545	https://commons.wikimedia.org/wiki/File:Adana1.jpg	Anatolianpride	Public domain	
56	Kocaeli	city	\N	\N	t	40.76444444444444	29.945	Q83965	https://commons.wikimedia.org/wiki/File:Kocaeli_location_districts.svg	The Emirr	CC BY 3.0	https://creativecommons.org/licenses/by/3.0
57	Giresun	city	\N	\N	t	40.579722222222	38.594444444444	Q482779	https://commons.wikimedia.org/wiki/File:Giresun_location_districts.png	Batuhan duz	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
61	Mersin	city	\N	\N	t	36.678611111111	33.805277777778	Q132637	https://commons.wikimedia.org/wiki/File:Mersin_districts.png	No machine-readable author provided. Rarelibra assumed (based on copyright claims).	Public domain	
62	Diyarbakır	city	\N	\N	t	37.910833333333	40.236666666667	Q83387	https://commons.wikimedia.org/wiki/File:City_of_Diyarbak%C4%B1r.jpg	Diyarbakirmosque218.jpg:Soman\nDiyarbakr Western City Wall.JPG: Bjørn Christian Tørrissen\nSeyrangeha Parkormanê Amed 2010.JPG: MikaelF\nDeriyê Çiyê Amed 2010.JPG: MikaelF\nOnGozluBridge.jpg: Noumenon\nNebi Mosque (6526104263).jpg: Magnus Manske\nGazi Pavillion.jpg: Cemallamec\nMinareya Çarling Amed 2010.JPG:MikaelF	CC BY 3.0	https://creativecommons.org/licenses/by/3.0
63	Berlin	city	\N	\N	t	52.516666666667	13.383333333333	Q64	https://commons.wikimedia.org/wiki/File:Cityscape_Berlin.jpg	Thomas Wolf, www.foto-tw.de	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
64	Münih	city	\N	\N	t	48.1375	11.575	Q1726	https://commons.wikimedia.org/wiki/File:Stadtbild_M%C3%BCnchen.jpg	Thomas Wolf, www.foto-tw.de	CC BY-SA 3.0 de	https://creativecommons.org/licenses/by-sa/3.0/de/deed.en
67	Köln	city	\N	\N	t	50.942222222222	6.9577777777778	Q365	https://commons.wikimedia.org/wiki/File:Stadtbild_K%C3%B6ln_(50MP).jpg	Thomas Wolf, www.foto-tw.de	CC BY-SA 3.0 de	https://creativecommons.org/licenses/by-sa/3.0/de/deed.en
68	Essen	city	\N	\N	t	51.450833333333	7.0130555555556	Q2066	https://commons.wikimedia.org/wiki/File:Aerial_view_of_Essen.jpg	Drdavid41	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
69	Paris	city	\N	\N	t	48.85666666666667	2.352222222222222	Q90	https://commons.wikimedia.org/wiki/File:La_Tour_Eiffel_vue_de_la_Tour_Saint-Jacques,_Paris_ao%C3%BBt_2014_(2).jpg	Yann Caradec from Paris, France	CC BY-SA 2.0	https://creativecommons.org/licenses/by-sa/2.0
71	Marsilya	city	\N	\N	t	43.296666666667	5.3763888888889	Q23482	https://commons.wikimedia.org/wiki/File:View_of_Marseille_from_Notre-Dame_de_la_Garde_4.jpg	kallerna	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
72	Nice	city	\N	\N	t	43.701944444444	7.2683333333333	Q33959	https://commons.wikimedia.org/wiki/File:Port_Of_Nice,_C%C3%B4te_d%27Azur.jpg	Moody Dreiza (Moody751 at English Wikipedia)	CC BY 2.5	https://creativecommons.org/licenses/by/2.5
73	Roma	city	\N	\N	t	41.893055555556	12.482777777778	Q220	https://commons.wikimedia.org/wiki/File:Rome_Skyline_(8012016319).jpg	Bert Kaufmann from Roermond, Netherlands	CC BY-SA 2.0	https://creativecommons.org/licenses/by-sa/2.0
74	Milano	city	\N	\N	t	45.466944444444	9.19	Q490	https://commons.wikimedia.org/wiki/File:Milano,_Duomo_with_Milan_Cathedral_and_Galleria_Vittorio_Emanuele_II,_2016.jpg	Steffen Schmitz	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
77	Napoli	city	\N	\N	t	40.83583333333333	14.248611111111112	Q2634	https://commons.wikimedia.org/wiki/File:Naples_from_the_Castello_Sant_Elmo_with_Abbazia_San_Martino_the_port_and_the_Vesuv.jpg	This Photo was taken by Wolfgang Moroder.  \n\nFeel free to use my photos, but please mention me as the author and send me a  message. \n\n\n\nThis image is not in the public domain. Please respect the copyright protection. It may only be used according to the rules mentioned here. This specifically excludes use in social media, if applicable terms of the licenses listed here are not appropriate.\n\n\n\nPlease do not upload an updated image here without consultation with the Author. The author would like to make corrections only at his own source. This ensures that the changes are preserved.Please if you think that any changes should be required, please inform the author.Otherwise you can upload a new image with a new name. Please use one of the templates derivative or extract.	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
78	Madrid	city	\N	\N	t	40.41694444444445	-3.703333333333333	Q2807	https://commons.wikimedia.org/wiki/File:Madrid_(38624991251).jpg	Dmitry Dzhus from London	CC BY 2.0	https://creativecommons.org/licenses/by/2.0
79	Barselona	city	\N	\N	t	41.3825	2.1769444444444	Q1492	https://commons.wikimedia.org/wiki/File:Aerial_view_of_La_Sagrada_Familia,_Barcelona,_Spain_(51227006134).jpg	dronepicr	CC BY 2.0	https://creativecommons.org/licenses/by/2.0
82	Granada	city	\N	\N	t	37.175	-3.6	Q8810	https://commons.wikimedia.org/wiki/File:%22Der_Blick_von_der_Alhambra_auf_Granada_ist_einfach_atemberaubend%22._01.jpg	Holger Uwe Schmitt	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
83	Londra	city	\N	\N	t	51.507222222222	-0.1275	Q84	https://commons.wikimedia.org/wiki/File:London_Skyline_(125508655).jpeg	Ilya Grigorik	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
84	Manchester	city	\N	\N	t	53.47944444444445	-2.245277777777778	Q18125	https://commons.wikimedia.org/wiki/File:Manchester_from_the_Sky,_2008.jpg	Daniel Nisbet from Manchester, United Kingdom	CC BY 2.0	https://creativecommons.org/licenses/by/2.0
85	Edinburgh	city	\N	\N	t	55.95333333333333	-3.1891666666666665	Q23436	https://commons.wikimedia.org/wiki/File:Edinburgh_cityscapes_-_aerial_-_2025-04-19_20.jpg	瑞丽江的河水	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
88	Belfast	city	\N	\N	t	54.596666666666664	-5.93	Q10686	https://commons.wikimedia.org/wiki/File:Wikibelfast1.jpg	Conor2k10	Public domain	
91	Lahey	city	\N	\N	t	52.08	4.31	Q36600	https://commons.wikimedia.org/wiki/File:The_Hague_Montage_2021.png	Montage by Ætoms	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
93	Brüksel	city	\N	\N	t	50.846666666666664	4.351666666666667	Q239	https://commons.wikimedia.org/wiki/File:Brussels_view_from_Mont_des_Arts,_Brussels,_Belgium_(cropped).jpg	Ank Kumar	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
94	Brugge	city	\N	\N	t	51.208888888888886	3.2241666666666666	Q12994	https://commons.wikimedia.org/wiki/File:Brugge-CanalRozenhoedkaai.JPG	Jean-Christophe BENOIST	CC BY 2.5	https://creativecommons.org/licenses/by/2.5
96	Lüksemburg	city	\N	\N	t	49.61138888888889	6.13	Q1842	https://commons.wikimedia.org/wiki/File:Luxemburg.jpg	Streppel	CC BY-SA 3.0	http://creativecommons.org/licenses/by-sa/3.0/
97	Budapeşte	city	\N	\N	t	47.498333333333	19.040833333333	Q1781	https://commons.wikimedia.org/wiki/File:Budapest,_Hungary_(explored)_(14995308504).jpg	Thomas Depenbusch (Depi) from Cologne, Germany	CC BY 2.0	https://creativecommons.org/licenses/by/2.0
100	Salzburg	city	\N	\N	t	47.8	13.045	Q34713	https://commons.wikimedia.org/wiki/File:Salzburg_Altstadt_vom_M%C3%B6nchsberg.jpg	Photo: Andreas Praefcke	CC BY 3.0	https://creativecommons.org/licenses/by/3.0
103	Brno	city	\N	\N	t	49.195277777778	16.608333333333	Q14960	https://commons.wikimedia.org/wiki/File:Brno,_%C5%A0t%C3%BD%C5%99ice,_Pra%C5%BE%C3%A1kova,_v%C3%BDhled_z_AZ_Toweru_(2013-05-22;_28).jpg	Harold	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
104	Varşova	city	\N	\N	t	52.23	21.011111111111113	Q270	https://commons.wikimedia.org/wiki/File:Castle_Square_(22346p).jpg	Rhododendrites	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
106	Gdańsk	city	\N	\N	t	54.3482907	18.6540233	Q1792	https://commons.wikimedia.org/wiki/File:Calle_Dlugie_Pobrzeze,_Gdansk,_Polonia,_2013-05-20,_DD_05.jpg	Diego Delso	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
108	Selanik	city	\N	\N	t	40.640277777777776	22.935555555555556	Q17151	https://commons.wikimedia.org/wiki/File:Thessalonica_Montage_L.png	SilentResident (compilation, sources to attribute see above; if any of the sources used in the Montage are removed from Wikimedia Commons, or better ones are found, please inform its creator so that they can update it. You can contact the creator by leaving a message here: [1])	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
109	Kandiye	city	\N	\N	t	35.34027777777778	25.134444444444444	Q160544	https://commons.wikimedia.org/wiki/File:Panoramic_of_Heraklion.jpg	Bernard Gagnon	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
111	St. Petersburg	city	\N	\N	t	59.95	30.316666666667	Q656	https://commons.wikimedia.org/wiki/File:Peter_%26_Paul_fortress_in_SPB_03.jpg	Florstein (Telegram:WikiPhoto.Space)	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
112	Kazan	city	\N	\N	t	55.790833333333	49.114444444444	Q900	https://commons.wikimedia.org/wiki/File:KAZ_Collage_2015.png	A.Savin, Ilya Tsvetkov, Денис Петьовка, NoPlayerUfa, TY-214, AlexTref871	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
113	Soçi	city	\N	\N	t	43.585277777778	39.720277777778	Q39420	https://commons.wikimedia.org/wiki/File:%D0%A1%D0%BE%D1%87%D0%B8-%D0%BA%D0%BE%D0%BB%D0%BB%D0%B0%D0%B61.jpg	Георгий Долгопский	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
114	Vladivostok	city	\N	\N	t	43.115	131.8852777777778	Q959	https://commons.wikimedia.org/wiki/File:Views_of_Vladivostok_(October_2024)-0_3.jpg	Vyacheslav Bukharov	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
115	Yakutsk	city	\N	\N	t	62.027222222222	129.73194444444	Q6610	https://commons.wikimedia.org/wiki/File:%D0%9F%D1%80%D0%BE%D1%81%D0%BF%D0%B5%D0%BA%D1%82_%D0%9B%D0%B5%D0%BD%D0%B8%D0%BD%D0%B0_%D0%B2%D0%BE%D0%B7%D0%BB%D0%B5_%D0%BE%D1%81%D1%82%D0%B0%D0%BD%D0%BE%D0%B2%D0%BA%D0%B8_%C2%AB%D0%9A%D0%B8%D0%BD%D0%BE%D1%82%D0%B5%D0%B0%D1%82%D1%80_%D0%A6%D0%B5%D0%BD%D1%82%D1%80%D0%B0%D0%BB%D1%8C%D0%BD%D1%8B%D0%B9%C2%BB.jpg	A. L. (loading)	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
118	Şeki	city	\N	\N	t	41.191944444444	47.170555555556	Q234783	https://commons.wikimedia.org/wiki/File:%C5%9E%C9%99ki_%C5%9F%C9%99h%C9%99ri_%C3%BCmumi_g%C3%B6r%C3%BCn%C3%BC%C5%9F._%C3%A7ayk%C9%99nar%C4%B1.jpg	Sefer azeri	CC0	http://creativecommons.org/publicdomain/zero/1.0/deed.en
119	Tiflis	city	\N	\N	t	41.7225	44.7925	Q994	https://commons.wikimedia.org/wiki/File:View_of_Tbilisi_from_Tabori_Church_2023-10-08-2.jpg	Alexey Komarov	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
121	Kutaisi	city	\N	\N	t	42.27166666666667	42.705555555555556	Q172415	https://commons.wikimedia.org/wiki/File:Downtown_Kutaisi_%26_White_Bridge_as_seen_from_Mt_Gora_(August_2011)-cropped.jpg	Kober	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
122	Dublin	city	\N	\N	t	53.34972222222222	-6.260277777777778	Q1761	https://commons.wikimedia.org/wiki/File:Dublin_-_aerial_-_2025-07-07_01.jpg	瑞丽江的河水	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
128	Güzelyurt	city	\N	\N	t	35.19777737	32.99274853	Q830638	https://commons.wikimedia.org/wiki/File:Morphou_orange_monument.jpg	Seksen iki yüz kırk beş	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
129	Tahran	city	\N	\N	t	35.68888888888889	51.389722222222225	Q3616	https://commons.wikimedia.org/wiki/File:North_of_tehran.jpg	Amir Pashaei	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
130	İsfahan	city	\N	\N	t	32.6525	51.67472222222222	Q42053	https://commons.wikimedia.org/wiki/File:Naghshe_jahan_01.jpg	Pedram forouzanfar	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
131	Şiraz	city	\N	\N	t	29.610277777777778	52.53111111111111	Q6397066	https://commons.wikimedia.org/wiki/File:Darvaze_Ghoran11.jpg	آرش (Arche)	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
134	Almatı	city	\N	\N	t	43.24	76.915	Q35493	https://commons.wikimedia.org/wiki/File:13_%D0%92%D0%B8%D0%B4_%D0%BD%D0%B0_%D0%90%D0%BB%D0%BC%D0%B0-%D0%90%D1%82%D1%83_%D1%81_%D0%B3%D0%BE%D1%80%D1%8B_%D0%9A%D0%BE%D0%BA_%D0%A2%D1%8E%D0%B1%D0%B5.jpg	Marat Rysbekov	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
135	Tokyo	city	\N	\N	t	35.68944444444445	139.69166666666666	Q1490	https://commons.wikimedia.org/wiki/File:Skyscrapers_of_Shinjuku_2009_January_(revised).jpg	Morio	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
136	Kyoto	city	\N	\N	t	35.01161111111111	135.76811111111112	Q34600	https://commons.wikimedia.org/wiki/File:Pedestrian_road_with_pavements,_paper_umbrellas_and_people_in_yukata,_Higashiyama-ku,_Kyoto,_Japan.jpg	Basile Morin	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
139	Seul	city	\N	\N	t	37.56	126.99	Q8684	https://commons.wikimedia.org/wiki/File:%EB%8D%95%EC%88%98%EA%B6%81%EC%9D%98_%EA%B0%80%EC%9D%84.jpg	라성민	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
140	Busan	city	\N	\N	t	35.18	129.075	Q16520	https://commons.wikimedia.org/wiki/File:Korea-Busan-Busan_Tower-01.jpg	by lwy	CC BY 2.0	https://creativecommons.org/licenses/by/2.0
141	Incheon	city	\N	\N	t	37.463888888889	126.64861111111	Q20934	https://commons.wikimedia.org/wiki/File:Incheon_Cityscape.jpg	JNicol	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
142	Pyongyang	city	\N	\N	t	39.016666666666666	125.7475	Q18808	https://commons.wikimedia.org/wiki/File:Panoramic_view_from_Juche_Tower.jpg	Christophe95	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
145	Şanghay	city	\N	\N	t	31.2325	121.46916666666667	Q8686	https://commons.wikimedia.org/wiki/File:Shanghai_montage.png	ASDFGHJ, pontmarcheur (compilations, for proper attribution you have to name the authors of source images	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
146	Guangzhou	city	\N	\N	t	23.13	113.26	Q16572	https://commons.wikimedia.org/wiki/File:Canton_Tower_20220626_(cropped).jpg	Tim Wu	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
147	Şenzen	city	\N	\N	t	22.546666666666667	114.05444444444444	Q15174	https://commons.wikimedia.org/wiki/File:The_west_panorama_of_Shenzhen2021.jpg	Charlie fong	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
148	Xi'an	city	\N	\N	t	34.26111111111111	108.94222222222223	Q5826	https://commons.wikimedia.org/wiki/File:%E8%A5%BF%E5%AE%89%E9%92%9F%E6%A5%BC2020_(1).jpg	ScareCriterion12	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
150	Mumbai	city	\N	\N	t	19.075833333333332	72.8775	Q1156	https://commons.wikimedia.org/wiki/File:Panoramic_view_of_Taj_Palace_Hotel_and_Taj_Tower_with_the_iconic_Gateway_of_India_in_the_background_(cropped).jpg	iMahesh	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
151	Jaipur	city	\N	\N	t	26.915	75.82	Q66485	https://commons.wikimedia.org/wiki/File:Jaipur_Montage.png	see above. Compilation: Indianhilbilly	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
152	Agra	city	\N	\N	t	27.18	78.02	Q42941	https://commons.wikimedia.org/wiki/File:Aks_The_Reflection_Taj_Mahal.jpg	Antrix3	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
155	Lahor	city	\N	\N	t	31.549722222222	74.343611111111	Q11739	https://commons.wikimedia.org/wiki/File:Eye_Of_Lahore_(Minar_e_Pakistan)_evening.jpg	Lime.adeel	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
156	Kudüs	city	\N	\N	t	31.776679	35.234156	Q1218	https://commons.wikimedia.org/wiki/File:Dome_of_the_Rock_seen_from_the_Mount_of_Olives_(12395649153)_(cropped).jpg	askii	CC BY-SA 2.0	https://creativecommons.org/licenses/by-sa/2.0
158	Gazze	city	\N	\N	t	31.5075	34.459722222222226	Q47492	https://commons.wikimedia.org/wiki/File:Images_of_war_23-25_from_Gaza,_by_Jaber_Badwen,_IMG_6060.jpg	Jaber Jehad Badwan	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
159	Kahire	city	\N	\N	t	30.044444444444444	31.235833333333332	Q85	https://commons.wikimedia.org/wiki/File:Cairo_Skyline_(2020).jpg	Faris El-Gwely	CC BY 4.0	https://creativecommons.org/licenses/by/4.0
162	Asvan	city	\N	\N	t	23.59	32.82	Q29937	https://commons.wikimedia.org/wiki/File:AswanHighDamSouth.jpg	Roland Unger	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
163	Pretoria	city	\N	\N	t	-25.746388888889	28.188055555556	Q3926	https://commons.wikimedia.org/wiki/File:Pretoria_CBD1.jpg	Petrus Potgieter, Petrus at en.wikipedia	Public domain	
164	Cape Town	city	\N	\N	t	-33.92527777777778	18.42388888888889	Q5465	https://commons.wikimedia.org/wiki/File:Ciudad_del_Cabo_desde_Cabeza_de_Le%C3%B3n,_Sud%C3%A1frica,_2018-07-22,_DD_34.jpg	Diego Delso	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
165	Bloemfontein	city	\N	\N	t	-29.1	26.216666666667	Q37701	https://commons.wikimedia.org/wiki/File:Bloemfontein,_Free_State,_South_Africa_(20351086709).jpg	South African Tourism from South Africa	CC BY 2.0	https://creativecommons.org/licenses/by/2.0
169	Kazablanka	city	\N	\N	t	33.599166666667	-7.62	Q7903	https://commons.wikimedia.org/wiki/File:Au_centre_de_Casablanca_(8177200639).jpg	Иерей Максим Массалитин from Rabat, Maroc	CC BY-SA 2.0	https://creativecommons.org/licenses/by-sa/2.0
170	Marakeş	city	\N	\N	t	31.62947	-7.98108	Q101625	https://commons.wikimedia.org/wiki/File:MoroccoMarrakech_townfromhill.jpg	CS.D.	CC BY-SA 3.0	http://creativecommons.org/licenses/by-sa/3.0/
171	Fes	city	\N	\N	t	34.04333333333334	-5.003333333333333	Q80985	https://commons.wikimedia.org/wiki/File:Medina_of_Fes,_Marocco.jpg	Petar Milošević	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
172	Washington DC	city	\N	\N	t	38.895	-77.036666666667	Q61	https://commons.wikimedia.org/wiki/File:Aerial_view_of_White_House_and_downtown,_Washington,_D.C_LCCN2010630891.jpg	Carol M. Highsmith	Public domain	
173	New York	city	\N	\N	t	40.71277777777778	-74.00611111111111	Q60	https://commons.wikimedia.org/wiki/File:NYC_Downtown_Manhattan_Skyline_seen_from_Paulus_Hook_2019-12-20_IMG_7347_FRD_(cropped).jpg	Fred Hsu on en.wikipedia	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
177	San Francisco	city	\N	\N	t	37.775	-122.41944444444445	Q62	https://commons.wikimedia.org/wiki/File:San_Francisco_from_the_Marin_Headlands_in_March_2019.jpg	Lightandtruth	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
178	Las Vegas	city	\N	\N	t	36.16722222222222	-115.14861111111111	Q23768	https://commons.wikimedia.org/wiki/File:Downtown_Las_Vegas_from_Stratosphere_3.jpg	Ken Lund from Las Vegas, Nevada, USA	CC BY-SA 2.0	https://creativecommons.org/licenses/by-sa/2.0
180	Toronto	city	\N	\N	t	43.670277777778	-79.386666666667	Q172	https://commons.wikimedia.org/wiki/File:Sunset_Toronto_Skyline_Panorama_Crop_from_Snake_Island.jpg	Jchmrt	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
181	Vancouver	city	\N	\N	t	49.26083333333333	-123.1138888888889	Q24639	https://commons.wikimedia.org/wiki/File:Skyline_of_Vancouver,_Canada.jpg	Quintin Soloviev	CC BY 4.0	https://creativecommons.org/licenses/by/4.0
183	Québec	city	\N	\N	t	46.816111	-71.224167	Q2145	https://commons.wikimedia.org/wiki/File:Buildings_and_Roads_of_Old_Quebec_City_14.jpg	Fabian Roudra Baroi	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
185	Cancún	city	\N	\N	t	21.161416111111112	-86.82481111111112	Q8969	https://commons.wikimedia.org/wiki/File:Canc%C3%BAnCollage.jpg	Microstar	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
186	Guadalajara	city	\N	\N	t	20.676388888888887	-103.34222222222222	Q9022	https://commons.wikimedia.org/wiki/File:Panor%C3%A1mica_Guadalajara_desde_edificio_Bansi_hacia_norte_(cropped).jpg	Isacdaavid	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
187	Brasília	city	\N	\N	t	-15.793888888889	-47.882777777778	Q2844	https://commons.wikimedia.org/wiki/File:Planalto_Central_(cropped).jpg	Arturdiasr	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
190	Salvador	city	\N	\N	t	-12.983055555555556	-38.492777777777775	Q36947	https://commons.wikimedia.org/wiki/File:SalvadorDaBahiaPalacioRioBranco.jpg		CC BY-SA 3.0	http://creativecommons.org/licenses/by-sa/3.0/
191	Sucre	city	\N	\N	t	-19.0475	-65.26	Q2907	https://commons.wikimedia.org/wiki/File:Sucre_Square.jpg	Parallelepiped09	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
192	La Paz	city	\N	\N	t	-16.495833333333334	-68.13333333333334	Q1491	https://commons.wikimedia.org/wiki/File:La_Paz-center.jpg		CC BY-SA 3.0	http://creativecommons.org/licenses/by-sa/3.0/
194	Bogotá	city	\N	\N	t	4.60971	-74.08175	Q2841	https://commons.wikimedia.org/wiki/File:Centro_internacional.JPG	Felipe Restrepo Acosta	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
195	Medellín	city	\N	\N	t	6.250200154878975	-75.56758450069736	Q48278	https://commons.wikimedia.org/wiki/File:Panor%C3%A1mica_de_Medell%C3%ADn_desde_el_Cerro_El_Picacho.jpg	Luis90f	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
197	Buenos Aires	city	\N	\N	t	-34.599722222222	-58.381944444444	Q1486	https://commons.wikimedia.org/wiki/File:Vista_a%C3%A9rea_de_la_Plaza_del_Congreso_10.jpg	ProtoplasmaKid	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
199	Mendoza	city	\N	\N	t	-32.889722222222225	-68.84444444444445	Q44237	https://commons.wikimedia.org/wiki/File:Ciudad_de_Mendoza,_la_cuarta_ciudad_m%C3%A1s_poblada_del_pa%C3%ADs..jpg	Itsmemarttin	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
200	Canberra	city	\N	\N	t	-35.293055555556	149.12694444444	Q3114	https://commons.wikimedia.org/wiki/File:Canberra_from_Mt_Ainslie_(5642431515).jpg	Tim J Keegan from Lake Macquarie, Australia	CC BY-SA 2.0	https://creativecommons.org/licenses/by-sa/2.0
201	Sidney	city	\N	\N	t	-33.867777777777775	151.21	Q3130	https://commons.wikimedia.org/wiki/File:00_3178_Sydney,_Australia.jpg	W. Bulach	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
202	Melbourne	city	\N	\N	t	-37.814166666666665	144.96305555555554	Q3141	https://commons.wikimedia.org/wiki/File:Melbourne_CBD_and_Ceremonial_Avenue_(in_2024)_as_seen_from_the_rooftop_of_Shrine_of_Remembrance.jpg	Shkuru Afshar	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
206	Auckland	city	\N	\N	t	-36.84916666666667	174.76527777777778	Q37100	https://commons.wikimedia.org/wiki/File:Auckland_CBD.jpg	ChewyPineapple	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
207	Mardin	city	\N	\N	t	37.31775	40.71533	Q131293	https://commons.wikimedia.org/wiki/File:Mardin_districts.png	No machine-readable author provided. Rarelibra assumed (based on copyright claims).	Public domain	
211	Pisa	city	\N	\N	t	43.716666666667	10.4	Q13375	https://commons.wikimedia.org/wiki/File:Pisa_-_veduta_dall%27aereo_4.JPG	Luca Aless	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
212	Porto Alegre	city	\N	\N	t	-30.032777777778	-51.23	Q40269	https://commons.wikimedia.org/wiki/File:Aerial_view_of_the_point_of_Porto_Alegre_extending_into_Gua%C3%ADba_Lake.jpg	TimBray	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
213	Oxford	city	\N	\N	t	51.751944444444	-1.2577777777778	Q34217	https://commons.wikimedia.org/wiki/File:Oxford_from_Boars_Hill.jpg	Andrew Gray	CC BY-SA 3.0	http://creativecommons.org/licenses/by-sa/3.0/
215	Novosibirsk	city	\N	\N	t	55.033333333333	82.916666666667	Q883	https://commons.wikimedia.org/wiki/File:Novosibirsk_view.jpg	Alex Polezhaev	CC BY 2.0	https://creativecommons.org/licenses/by/2.0
218	Chengdu	city	\N	\N	t	30.66	104.06333333333333	Q30002	https://commons.wikimedia.org/wiki/File:%E9%9B%AA%E5%B1%B1%E4%B8%8B%E7%9A%84%E6%88%90%E9%83%BD%E5%B8%82%E5%A4%A9%E9%99%85%E7%BA%BF_Chengdu_skyline_with_snow_capped_mountains.jpg	FISU	CC BY 3.0	https://creativecommons.org/licenses/by/3.0
220	İskenderun	city	\N	\N	t	36.587222222222	36.173333333333	Q174341	https://commons.wikimedia.org/wiki/File:City_View_of_Iskenderun_Turkey_-_panoramio.jpg	Chanilim714	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
223	Topkapı Sarayı	landmark	\N	\N	t	41.013	28.984	Q170495	https://commons.wikimedia.org/wiki/File:Topkapi_Palace_Seen_From_Harem.JPG	Bjørn Christian Tørrissen	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
224	Yerebatan Sarnıcı	landmark	\N	\N	t	41.0084038	28.9779209	Q216511	https://commons.wikimedia.org/wiki/File:Cisterna_Bas%C3%ADlica,_Estambul,_Turqu%C3%ADa,_2024-09-28,_DD_58-60_HDR.jpg	Diego Delso	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
226	Sultanahmet Camii	landmark	\N	\N	t	41.0053851	28.9768247	Q80541	https://commons.wikimedia.org/wiki/File:Exterior_of_Sultan_Ahmed_I_Mosque_in_Istanbul,_Turkey_002.jpg	Moonik	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
229	Efes Antik Kenti	landmark	\N	\N	t	37.94058	27.33939	Q47611	https://commons.wikimedia.org/wiki/File:Ephesus_Celsus_Library_Fa%C3%A7ade.jpg	Benh LIEU SONG	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
230	Saat Kulesi	landmark	\N	\N	t	38.41886111111111	27.128666666666668	Q3696052	https://commons.wikimedia.org/wiki/File:Izmir_square_clock_tower.jpg	User:Sailko	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
234	Aspendos	landmark	\N	\N	t	36.93889	31.17222	Q633757	https://commons.wikimedia.org/wiki/File:Aspendos_Amphitheatre.jpg	Saffron Blaze	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
235	Düden Şelalesi	landmark	\N	\N	t	36.9638	30.7269	Q2666468	https://commons.wikimedia.org/wiki/File:Upper_Duden_Falls.jpg	Saffron Blaze	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
237	Çifte Minareli Medrese	landmark	\N	\N	t	39.905806	41.278357	Q8077698	https://commons.wikimedia.org/wiki/File:%C3%87ifte_Minareli_Medrese_(Erzurum)_Exterior_front_side_in_2006_3278_straightened.jpg	Dosseman	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
238	Sümela Manastırı	landmark	\N	\N	t	40.69	39.65833333	Q1419157	https://commons.wikimedia.org/wiki/File:S%C3%BCmela_Manast%C4%B1r.jpg	Rotadefterim	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
241	Derinkuyu Yeraltı Şehri	landmark	\N	\N	t	38.373403	34.735034	Q1328958	https://commons.wikimedia.org/wiki/File:Derinkuyu_underground_city_50.jpg	DerinGök	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
243	Ulu Cami	landmark	\N	\N	t	40.183888888889	29.061944444444	Q32339	https://commons.wikimedia.org/wiki/File:71_Bursa_la_Grande_Moschea_(Edited).jpg	Beñat Irasuegi	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
244	Mevlâna Müzesi	landmark	\N	\N	t	37.87055556	32.50472222	Q902957	https://commons.wikimedia.org/wiki/File:Molavi1.JPG	User:دانقولا	CC0	http://creativecommons.org/publicdomain/zero/1.0/deed.en
247	Berlin Duvarı	landmark	\N	\N	t	52.504444444444445	13.44111111111111	Q5086	https://commons.wikimedia.org/wiki/File:Berlin_Wall_Potsdamer_Platz_November_1975_looking_east_crop.jpg	Edward Valachovic https://www.flickr.com/people/fauxaddress/	CC BY-SA 2.0	https://creativecommons.org/licenses/by-sa/2.0
248	Köln Katedrali	landmark	\N	\N	t	50.94138888888889	6.958333333333333	Q4176	https://commons.wikimedia.org/wiki/File:K%C3%B6lner_Dom_von_Osten.jpg	Thomas Wolf, www.foto-tw.de	CC BY-SA 3.0 de	https://creativecommons.org/licenses/by-sa/3.0/de/deed.en
249	Marienplatz	landmark	\N	\N	t	48.137222222222	11.575277777778	Q252648	https://commons.wikimedia.org/wiki/File:Marienplatz_und_Rathaus_M%C3%BCnchen.jpg	Burkhard Mücke	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
253	Notre Dame Katedrali	landmark	\N	\N	t	48.853	2.3498	Q2981	https://commons.wikimedia.org/wiki/File:Notre-Dame_de_Paris_2013-07-24.jpg	P e z i	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
257	Trevi Çeşmesi	landmark	\N	\N	t	41.900932251961315	12.48331263850277	Q185382	https://commons.wikimedia.org/wiki/File:Trevi_Fountain_-_Roma.jpg	NikonZ7II	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
258	Pisa Kulesi	landmark	\N	\N	t	43.72301	10.396624	Q39054	https://commons.wikimedia.org/wiki/File:Campanile_D%C3%B4me_-_Pise_(IT52)_-_2022-08-31_-_20.jpg	Chabe01	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
259	Rialto Köprüsü	landmark	\N	\N	t	45.438008	12.335639	Q52505	https://commons.wikimedia.org/wiki/File:Rialto_2025_4.jpg	kallerna	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
261	Sagrada Familia	landmark	\N	\N	t	41.40369	2.17433	Q48435	https://commons.wikimedia.org/wiki/File:SF_maig_2026.jpg	Canaan	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
264	Prado Müzesi	landmark	\N	\N	t	40.41388888888889	-3.692222222222222	Q160112	https://commons.wikimedia.org/wiki/File:Museo_del_Prado_2016_(25185969599).jpg	Emilio J. Rodríguez Posada	CC BY-SA 2.0	https://creativecommons.org/licenses/by-sa/2.0
266	Big Ben	landmark	\N	\N	t	51.50067	-0.12457	Q41225	https://commons.wikimedia.org/wiki/File:Elizabeth_Tower_and_the_north_front_of_the_Palace_of_Westminster,_London.jpg	Christian David	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
267	Tower Bridge	landmark	\N	\N	t	51.50555555555555	-0.07527777777777778	Q83125	https://commons.wikimedia.org/wiki/File:London_-_London_Tower_Bridge_-_140806_171049.jpg	Barcex	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
268	Buckingham Sarayı	landmark	\N	\N	t	51.501	-0.142	Q42182	https://commons.wikimedia.org/wiki/File:Buckingham_Palace,_London_-_April_2009.jpg	Diliff	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
270	Edinburgh Kalesi	landmark	\N	\N	t	55.9487	-3.20073	Q212065	https://commons.wikimedia.org/wiki/File:Edinburgh_Castle_from_the_Grassmarket.jpg	Stephencdickson	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
273	Atomium	landmark	\N	\N	t	50.895	4.3413888888889	Q180901	https://commons.wikimedia.org/wiki/File:Laeken_Atomium_06.jpg	Zairon	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
274	Grand Place	landmark	\N	\N	t	50.6062	3.38619	Q3113457	https://commons.wikimedia.org/wiki/File:Tournai_JPG02p.jpg	Jean-Pol GRANDMONT	CC BY 2.5	https://creativecommons.org/licenses/by/2.5
278	Schönbrunn Sarayı	landmark	\N	\N	t	48.18479	16.31227	Q131330	https://commons.wikimedia.org/wiki/File:Wien_-_Schloss_Sch%C3%B6nbrunn.JPG	C.Stadler/Bwag	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
281	Prag Kalesi	landmark	\N	\N	t	50.09	14.4	Q193369	https://commons.wikimedia.org/wiki/File:Castillo_de_Praga,_Praga,_Rep%C3%BAblica_Checa,_2022-07-02,_DD_209.jpg	Diego Delso	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
283	Akropolis	landmark	\N	\N	t	37.968417	23.728472	Q421084	https://commons.wikimedia.org/wiki/File:View_of_the_Acropolis_Museum_from_the_Acropolis_in_Athens.jpg	Yair-haklai	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
285	Aziz Vasil Katedrali	landmark	\N	\N	t	55.7525	37.62305555555555	Q129846	https://commons.wikimedia.org/wiki/File:00_0568_Saint_Basil%27s_Cathedral_-_Moscow.jpg	W. Bulach	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
286	Ermitaj Müzesi	landmark	\N	\N	t	59.940555555555555	30.31361111111111	Q132783	https://commons.wikimedia.org/wiki/File:Winter_Palace_Panorama_4.jpg	Florstein (Telegram:WikiPhoto.Space)	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
293	Nakş-ı Cihan Meydanı	landmark	\N	\N	t	32.65822222222222	51.67733333333334	Q4519	https://commons.wikimedia.org/wiki/File:Naghshe_Jahan_Square_Isfahan_modified2.jpg	Arad Mojtahedi	CC BY-SA 3.0	http://creativecommons.org/licenses/by-sa/3.0/
295	Tokyo Tower	landmark	\N	\N	t	35.658611111111114	139.74555555555557	Q183536	https://commons.wikimedia.org/wiki/File:Tokyo_Tower_2023.jpg	Akonnchiroll	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
301	Çin Seddi	landmark	\N	\N	t	40.43138888888889	116.56444444444445	Q12501	https://commons.wikimedia.org/wiki/File:Badaling_China_Great-Wall-of-China-06.jpg	CEphoto, Uwe Aranas	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
302	Terrakotta Ordusu	landmark	\N	\N	t	34.385	109.27305555555556	Q47672	https://commons.wikimedia.org/wiki/File:Terracotta_Army,_View_of_Pit_1.jpg	Jmhullot	CC BY 3.0	https://creativecommons.org/licenses/by/3.0
304	Tac Mahal	landmark	\N	\N	t	27.175	78.04194444444444	Q9141	https://commons.wikimedia.org/wiki/File:Taj_Mahal_(Edited).jpeg	Yann; edited by Jim Carter	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
306	Badşahi Camii	landmark	\N	\N	t	31.588055555555556	74.30944444444444	Q330872	https://commons.wikimedia.org/wiki/File:Badshahi_Mosque_July_1_2005_pic32_by_Ali_Imran_(1).jpg	Ali Imran	CC BY-SA 2.5	https://creativecommons.org/licenses/by-sa/2.5
308	Mescid-i Aksa	landmark	\N	\N	t	31.778	35.236	Q121610806	https://commons.wikimedia.org/wiki/File:Jerusalem-2013-Aerial-Temple_Mount_02.jpg	Godot13	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
311	Karnak Tapınağı	landmark	\N	\N	t	25.718372	32.65805	Q189392	https://commons.wikimedia.org/wiki/File:1st_Pylon_Karnak_Temple.JPG		Public domain	
313	II. Hasan Camii	landmark	\N	\N	t	33.60734166666667	-7.632561111111111	Q41346	https://commons.wikimedia.org/wiki/File:Sunshine_on_mosque_Hassan_II_in_Casablanca,_Morocco_-_Flickr_-_Milamber%27s_portfolio.jpg	Milamber's portfolio	CC BY 2.0	https://creativecommons.org/licenses/by/2.0
314	Özgürlük Heykeli	landmark	\N	\N	t	40.689209166667	-74.044425277778	Q9202	https://commons.wikimedia.org/wiki/File:Statue_of_Liberty_and_a_sightseeing_boat,_Liberty_Island,_New_York.jpg	Christian David	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
316	Central Park	landmark	\N	\N	t	40.7825	-73.966111111111	Q160409	https://commons.wikimedia.org/wiki/File:Southwest_corner_of_Central_Park,_looking_east,_NYC.jpg	Ed Yourdon from New York City, USA	CC BY-SA 2.0	https://creativecommons.org/licenses/by-sa/2.0
317	Golden Gate Köprüsü	landmark	\N	\N	t	37.819722222222	-122.47861111111	Q44440	https://commons.wikimedia.org/wiki/File:GoldenGateBridge-001.jpg	Rich Niewiroski Jr.	CC BY 2.5	https://creativecommons.org/licenses/by/2.5
320	Kurtarıcı İsa Heykeli	landmark	\N	\N	t	-22.951915648887244	-43.21046412278801	Q79961	https://commons.wikimedia.org/wiki/File:Christ_the_Redeemer_-_Cristo_Redentor.jpg	Arne Müseler	CC BY-SA 3.0 de	https://creativecommons.org/licenses/by-sa/3.0/de/deed.en
324	Sidney Opera Binası	landmark	\N	\N	t	-33.857058	151.214897	Q45178	https://commons.wikimedia.org/wiki/File:00_1375_Sydney_Opera_House_(Australia).jpg	W. Bulach	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
17	Avusturya	country	\N	\N	t	48	14	Q40	https://commons.wikimedia.org/wiki/File:Austria_-_Location_Map_(2019)_-_AUT_-_UNOCHA.svg	UN Office for the Coordination of Humanitarian Affairs (OCHA)	CC BY 3.0	https://creativecommons.org/licenses/by/3.0
28	Bolivya	country	\N	\N	t	-17.056869611111	-64.991228611111	Q750	https://commons.wikimedia.org/wiki/File:LagunaChiarKhota2013.jpg	Albert Backer	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
59	Samsun	city	\N	\N	t	41.286666666667	36.33	Q160450	https://commons.wikimedia.org/wiki/File:Samsun_-_panoramio_(11).jpg	sami yılmaz	CC BY 3.0	https://creativecommons.org/licenses/by/3.0
101	Innsbruck	city	\N	\N	t	47.268333333333	11.393333333333	Q1735	https://commons.wikimedia.org/wiki/File:Innsbruck_-_panoramio_(45).jpg	Michael aus Halle	CC BY-SA 3.0	https://creativecommons.org/licenses/by-sa/3.0
208	Edirne	city	\N	\N	t	41.67304	26.57361	Q43387	https://commons.wikimedia.org/wiki/File:Edirne_at_sunrise_21_52_30_274000.jpeg	Robot8A	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
219	Boston	city	\N	\N	t	42.360277777777775	-71.05777777777777	Q100	https://commons.wikimedia.org/wiki/File:Boston_from_the_Harbour,_Massachusetts_(493360)_(10772382303).jpg	Robert Linsdell from St. Andrews, Canada	CC BY 2.0	https://creativecommons.org/licenses/by/2.0
255	Kolezyum	landmark	\N	\N	t	41.890277777778	12.492222222222	Q10285	https://commons.wikimedia.org/wiki/File:Colosseo_2020.jpg	FeaturedPics	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
297	Fushimi Inari Tapınağı	landmark	\N	\N	t	34.967202	135.773386	Q714828	https://commons.wikimedia.org/wiki/File:Fushimiinari-taisha,_naihaiden-1.jpg	Saigen Jiro	CC0	http://creativecommons.org/publicdomain/zero/1.0/deed.en
325	Sky Tower	landmark	\N	\N	t	-36.84847222222222	174.76230555555554	Q722125	https://commons.wikimedia.org/wiki/File:Auckland_Sky_Tower_closeup.jpg	Orderinchaos	CC BY-SA 4.0	https://creativecommons.org/licenses/by-sa/4.0
\.


--
-- TOC entry 5065 (class 0 OID 16565)
-- Dependencies: 237
-- Data for Name: profiles; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.profiles (user_id, display_name, bio) FROM stdin;
1	Bedirhan Bayram	Yeni şehirler ve kültürler keşfetmeyi seviyorum.
2	Gökçe	Tarih ve mimari meraklısı.
3	Ahmet	Doğal güzelliklerin ve farklı kültürlerin peşinde.
\.


--
-- TOC entry 5063 (class 0 OID 16541)
-- Dependencies: 235
-- Data for Name: rating_criteria; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.rating_criteria (criterion_id, name, category) FROM stdin;
1	Mimari	geographic
2	Güvenlik	geographic
3	Sosyal Yaşam	geographic
4	Doğal Güzellik	geographic
5	Kültür ve Tarih	geographic
6	Gastronomi	geographic
7	Ulaşım	geographic
8	Temizlik	geographic
9	Görsel Etkileyicilik	landmark
10	Kültürel ve Tarihî Değer	landmark
11	Deneyim Kalitesi	landmark
12	Erişilebilirlik	landmark
13	Bakım ve Düzen	landmark
14	Özgünlük	landmark
15	Fiyat-Performans	common
16	Atmosfer	common
\.


--
-- TOC entry 5064 (class 0 OID 16549)
-- Dependencies: 236
-- Data for Name: ratings; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.ratings (review_id, criterion_id, score) FROM stdin;
1	9	8.0
1	10	7.1
1	11	7.5
1	12	6.4
1	13	8.1
1	14	8.4
1	15	6.9
1	16	6.3
3	1	8.5
3	2	8.0
3	3	9.3
3	4	6.4
3	5	9.1
3	6	9.9
3	7	7.9
3	8	8.0
3	15	8.7
3	16	6.1
4	1	9.8
4	2	6.3
4	3	8.5
4	4	8.2
4	5	6.4
4	6	8.4
4	7	6.1
4	8	8.6
4	15	9.5
4	16	9.5
6	9	8.1
6	10	7.0
6	11	7.4
6	12	8.5
6	13	8.7
6	14	7.8
6	15	8.5
6	16	9.7
7	1	7.1
7	2	8.1
7	3	8.8
7	4	7.8
7	5	8.3
7	6	6.6
7	7	6.9
7	8	8.1
7	15	6.7
7	16	8.6
8	1	9.8
8	2	8.3
8	3	6.1
8	4	8.1
8	5	9.0
8	6	7.9
8	7	9.5
8	8	6.8
8	15	8.0
8	16	9.2
10	1	7.5
10	2	6.1
10	3	7.8
10	4	7.2
10	5	8.9
10	6	7.9
10	7	9.2
10	8	8.1
10	15	7.2
10	16	7.6
11	1	8.1
11	2	6.3
11	3	7.0
11	4	6.7
11	5	8.9
11	6	9.1
11	7	7.0
11	8	8.8
11	15	9.4
11	16	6.2
12	1	6.4
12	2	6.6
12	3	8.6
12	4	6.9
12	5	7.7
12	6	9.7
12	7	7.8
12	8	8.1
12	15	8.3
12	16	7.1
5	1	7.9
5	2	7.3
5	3	7.5
5	4	6.9
5	5	9.6
5	6	9.8
5	7	6.9
5	8	6.2
5	15	6.9
5	16	6.0
9	1	7.8
9	2	7.1
9	3	6.2
9	4	7.3
9	5	7.6
9	6	6.5
9	7	7.3
9	8	8.7
9	15	8.7
9	16	7.7
13	1	7.0
13	2	2.0
13	3	7.0
13	4	6.0
13	5	6.0
13	6	10.0
13	7	6.0
13	8	4.0
13	15	8.0
13	16	7.0
2	1	9.4
2	2	9.3
2	3	8.6
2	4	9.7
2	5	6.2
2	6	9.5
2	7	9.4
2	8	8.1
2	15	7.3
2	16	9.0
\.


--
-- TOC entry 5061 (class 0 OID 16524)
-- Dependencies: 233
-- Data for Name: reviews; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.reviews (review_id, visit_id, comment, created_at, updated_at) FROM stdin;
1	1	İstanbul manzarası oldukça etkileyici.	2026-12-06 21:00:25.031427+03	2026-12-06 21:00:25.031427+03
3	6	Doğal güzellikleri ve atmosferi harika.	2026-12-06 21:00:25.031427+03	2026-12-06 21:00:25.031427+03
5	3	Kültürel ve doğal çeşitliliği oldukça yüksek.	2026-12-06 21:00:25.031427+03	2026-12-06 21:00:25.031427+03
6	8	Manzarası güzel ancak oldukça kalabalık.	2026-12-06 21:00:25.031427+03	2026-12-06 21:00:25.031427+03
7	9	Mimarisini ve şehir atmosferini çok beğendim.	2026-12-06 21:00:25.031427+03	2026-12-06 21:00:25.031427+03
8	10	Tarihî açıdan çok zengin bir şehir.	2026-12-06 21:00:25.031427+03	2026-12-06 21:00:25.031427+03
9	11	Tarihî dokusu güzel fakat oldukça kalabalık.	2026-12-06 21:00:25.031427+03	2026-12-06 21:00:25.031427+03
10	12	Ulaşımı düzenli ve kültürel açıdan zengin.	2026-12-06 21:00:25.031427+03	2026-12-06 21:00:25.031427+03
11	13	Sakin ve yaşanabilir bir şehir.	2026-12-06 21:00:25.031427+03	2026-12-06 21:00:25.031427+03
12	14	Sosyal yaşamı güzel fakat ulaşımı yorucu.	2026-12-06 21:00:25.031427+03	2026-12-06 21:00:25.031427+03
4	7	Doğası güzel, sakin ve yaşanabilir bir şehir.	2026-12-06 21:00:25.031427+03	2026-12-06 21:03:42.220546+03
13	33	Harikaydı	2026-12-07 08:57:04.045888+03	2026-12-07 08:57:04.045888+03
2	5	Mimarisi ve sosyal yaşamı çok etkileyici.	2026-12-06 21:00:25.031427+03	2026-12-07 09:01:49.80815+03
\.


--
-- TOC entry 5048 (class 0 OID 16399)
-- Dependencies: 220
-- Data for Name: users; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.users (user_id, username, email, password_hash, is_admin, created_at) FROM stdin;
1	bedirhan	demo1@example.com	scrypt:32768:8:1$X29xl1qKaE9PKJ6f$331f9faf5f3f17743313020fb83b5a971870c3f4eef42912a06cbfcba68687bf7918873086797e838146b9d2220b47e223405ae6a5a330a91b943c1ea0dbb327	t	2026-12-06 20:57:23.012531+03
2	gezgin01	demo2@example.com	scrypt:32768:8:1$yxFfrM0IAxnesBN5$a98caf37763ca44ab8230978a771f0e62caa104a6a6f9b99f0e827317e456c325a54c2162bf27aa356731281ee7cfcf8f51f8e5a69664f0c9f6a53bde9227bee	f	2026-12-06 20:57:23.012531+03
3	gezgin02	demo3@example.com	scrypt:32768:8:1$dgDqV9MSGIZDwwLb$9f801210f3d18ae898f6f07b408607e7493fac0bf46948a5cc8eded4d19549dbe6c608478910ee7a74d2159ecb013740244a84dfe3dcc73175ed58c2177029a3	f	2026-12-06 20:57:23.012531+03
\.


--
-- TOC entry 5057 (class 0 OID 16489)
-- Dependencies: 229
-- Data for Name: visit_purposes; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.visit_purposes (purpose_id, name) FROM stdin;
1	Tatil
2	İş
3	Eğitim
4	Aile ve Arkadaş Ziyareti
5	Transit Geçiş
6	Kültürel Gezi
7	Sağlık
8	Diğer
\.


--
-- TOC entry 5059 (class 0 OID 16497)
-- Dependencies: 231
-- Data for Name: visits; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.visits (visit_id, user_id, place_id, purpose_id, first_visit_date, last_visit_date, notes, is_automatic) FROM stdin;
1	1	222	\N	2026-06-15	2026-06-15	\N	f
4	1	251	\N	2025-08-18	2025-08-18	\N	f
6	1	45	\N	2026-07-20	2026-07-20	\N	f
7	1	44	\N	2026-03-10	2026-03-10	\N	f
8	2	222	\N	2026-05-12	2026-05-12	\N	f
9	2	79	\N	2025-07-15	2025-07-15	\N	f
10	2	73	\N	2025-07-20	2025-07-20	\N	f
12	3	63	\N	2025-12-10	2025-12-10	\N	f
13	3	44	\N	2026-09-20	2026-09-20	\N	f
14	3	42	\N	2026-04-10	2026-04-10	\N	f
15	3	41	\N	2026-02-15	2026-02-15	\N	f
16	1	69	\N	2025-08-18	2025-08-18	\N	t
17	1	3	\N	2025-08-18	2025-08-18	\N	t
11	2	42	\N	2026-05-12	2026-05-12	\N	f
23	2	5	\N	2025-07-15	2025-07-15	\N	t
24	2	4	\N	2025-07-20	2025-07-20	\N	t
22	2	1	\N	2026-05-12	2026-05-12	\N	t
26	3	2	\N	2025-12-10	2025-12-10	\N	t
27	3	1	\N	2026-02-15	2026-09-20	\N	t
30	1	221	\N	2026-11-25	2026-11-25	\N	f
2	1	42	\N	2026-06-15	2026-11-25	\N	t
33	1	55	1	2026-12-07	2026-12-07		f
3	1	1	\N	2026-03-10	2026-12-07	\N	t
5	1	79	\N	2025-08-12	2025-08-12		f
18	1	5	\N	2025-08-12	2025-08-12	\N	t
\.


--
-- TOC entry 5067 (class 0 OID 16593)
-- Dependencies: 239
-- Data for Name: wishlist; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.wishlist (user_id, place_id, added_at) FROM stdin;
1	255	2026-12-06 21:02:11.321916+03
1	173	2026-12-06 21:02:11.321916+03
1	135	2026-12-06 21:02:11.321916+03
1	83	2026-12-06 21:02:11.321916+03
2	136	2026-12-06 21:02:11.321916+03
2	102	2026-12-06 21:02:11.321916+03
2	69	2026-12-06 21:02:11.321916+03
3	139	2026-12-06 21:02:11.321916+03
3	110	2026-12-06 21:02:11.321916+03
3	89	2026-12-06 21:02:11.321916+03
1	185	2026-12-07 08:59:35.966262+03
\.


--
-- TOC entry 5073 (class 0 OID 0)
-- Dependencies: 217
-- Name: continents_continent_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.continents_continent_id_seq', 7, true);


--
-- TOC entry 5074 (class 0 OID 0)
-- Dependencies: 225
-- Name: landmark_types_type_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.landmark_types_type_id_seq', 13, true);


--
-- TOC entry 5075 (class 0 OID 0)
-- Dependencies: 221
-- Name: places_place_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.places_place_id_seq', 331, true);


--
-- TOC entry 5076 (class 0 OID 0)
-- Dependencies: 234
-- Name: rating_criteria_criterion_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.rating_criteria_criterion_id_seq', 16, true);


--
-- TOC entry 5077 (class 0 OID 0)
-- Dependencies: 232
-- Name: reviews_review_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.reviews_review_id_seq', 16, true);


--
-- TOC entry 5078 (class 0 OID 0)
-- Dependencies: 219
-- Name: users_user_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.users_user_id_seq', 4, true);


--
-- TOC entry 5079 (class 0 OID 0)
-- Dependencies: 228
-- Name: visit_purposes_purpose_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.visit_purposes_purpose_id_seq', 8, true);


--
-- TOC entry 5080 (class 0 OID 0)
-- Dependencies: 230
-- Name: visits_visit_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.visits_visit_id_seq', 41, true);


--
-- TOC entry 4845 (class 2606 OID 16449)
-- Name: cities cities_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cities
    ADD CONSTRAINT cities_pkey PRIMARY KEY (place_id);


--
-- TOC entry 4829 (class 2606 OID 16397)
-- Name: continents continents_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.continents
    ADD CONSTRAINT continents_name_key UNIQUE (name);


--
-- TOC entry 4831 (class 2606 OID 16395)
-- Name: continents continents_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.continents
    ADD CONSTRAINT continents_pkey PRIMARY KEY (continent_id);


--
-- TOC entry 4841 (class 2606 OID 16433)
-- Name: countries countries_iso_code_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.countries
    ADD CONSTRAINT countries_iso_code_key UNIQUE (iso_code);


--
-- TOC entry 4843 (class 2606 OID 16431)
-- Name: countries countries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.countries
    ADD CONSTRAINT countries_pkey PRIMARY KEY (place_id);


--
-- TOC entry 4873 (class 2606 OID 16582)
-- Name: favorites favorites_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.favorites
    ADD CONSTRAINT favorites_pkey PRIMARY KEY (user_id, place_id);


--
-- TOC entry 4847 (class 2606 OID 16467)
-- Name: landmark_types landmark_types_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.landmark_types
    ADD CONSTRAINT landmark_types_name_key UNIQUE (name);


--
-- TOC entry 4849 (class 2606 OID 16465)
-- Name: landmark_types landmark_types_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.landmark_types
    ADD CONSTRAINT landmark_types_pkey PRIMARY KEY (type_id);


--
-- TOC entry 4851 (class 2606 OID 16472)
-- Name: landmarks landmarks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.landmarks
    ADD CONSTRAINT landmarks_pkey PRIMARY KEY (place_id);


--
-- TOC entry 4839 (class 2606 OID 16421)
-- Name: places places_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.places
    ADD CONSTRAINT places_pkey PRIMARY KEY (place_id);


--
-- TOC entry 4871 (class 2606 OID 16571)
-- Name: profiles profiles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_pkey PRIMARY KEY (user_id);


--
-- TOC entry 4865 (class 2606 OID 16548)
-- Name: rating_criteria rating_criteria_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rating_criteria
    ADD CONSTRAINT rating_criteria_name_key UNIQUE (name);


--
-- TOC entry 4867 (class 2606 OID 16546)
-- Name: rating_criteria rating_criteria_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rating_criteria
    ADD CONSTRAINT rating_criteria_pkey PRIMARY KEY (criterion_id);


--
-- TOC entry 4869 (class 2606 OID 16554)
-- Name: ratings ratings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ratings
    ADD CONSTRAINT ratings_pkey PRIMARY KEY (review_id, criterion_id);


--
-- TOC entry 4861 (class 2606 OID 16532)
-- Name: reviews reviews_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reviews
    ADD CONSTRAINT reviews_pkey PRIMARY KEY (review_id);


--
-- TOC entry 4863 (class 2606 OID 16534)
-- Name: reviews reviews_visit_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reviews
    ADD CONSTRAINT reviews_visit_id_key UNIQUE (visit_id);


--
-- TOC entry 4833 (class 2606 OID 16411)
-- Name: users users_email_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_email_key UNIQUE (email);


--
-- TOC entry 4835 (class 2606 OID 16407)
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (user_id);


--
-- TOC entry 4837 (class 2606 OID 16409)
-- Name: users users_username_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_username_key UNIQUE (username);


--
-- TOC entry 4853 (class 2606 OID 16495)
-- Name: visit_purposes visit_purposes_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.visit_purposes
    ADD CONSTRAINT visit_purposes_name_key UNIQUE (name);


--
-- TOC entry 4855 (class 2606 OID 16493)
-- Name: visit_purposes visit_purposes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.visit_purposes
    ADD CONSTRAINT visit_purposes_pkey PRIMARY KEY (purpose_id);


--
-- TOC entry 4857 (class 2606 OID 16505)
-- Name: visits visits_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.visits
    ADD CONSTRAINT visits_pkey PRIMARY KEY (visit_id);


--
-- TOC entry 4859 (class 2606 OID 16507)
-- Name: visits visits_user_id_place_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.visits
    ADD CONSTRAINT visits_user_id_place_id_key UNIQUE (user_id, place_id);


--
-- TOC entry 4875 (class 2606 OID 16598)
-- Name: wishlist wishlist_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wishlist
    ADD CONSTRAINT wishlist_pkey PRIMARY KEY (user_id, place_id);


--
-- TOC entry 4896 (class 2620 OID 16616)
-- Name: visits auto_parent_visit; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER auto_parent_visit AFTER INSERT OR UPDATE OF first_visit_date, last_visit_date ON public.visits FOR EACH ROW EXECUTE FUNCTION public.fn_auto_parent_visit();


--
-- TOC entry 4897 (class 2620 OID 16610)
-- Name: reviews update_review_timestamp; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_review_timestamp BEFORE UPDATE ON public.reviews FOR EACH ROW EXECUTE FUNCTION public.fn_update_review_timestamp();


--
-- TOC entry 4899 (class 2620 OID 16612)
-- Name: favorites validate_favorite; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER validate_favorite BEFORE INSERT OR UPDATE ON public.favorites FOR EACH ROW EXECUTE FUNCTION public.fn_validate_favorite();


--
-- TOC entry 4898 (class 2620 OID 16614)
-- Name: ratings validate_rating_criterion; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER validate_rating_criterion BEFORE INSERT OR UPDATE ON public.ratings FOR EACH ROW EXECUTE FUNCTION public.fn_validate_rating_criterion();


--
-- TOC entry 4879 (class 2606 OID 16455)
-- Name: cities cities_country_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cities
    ADD CONSTRAINT cities_country_id_fkey FOREIGN KEY (country_id) REFERENCES public.countries(place_id);


--
-- TOC entry 4880 (class 2606 OID 16450)
-- Name: cities cities_place_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cities
    ADD CONSTRAINT cities_place_id_fkey FOREIGN KEY (place_id) REFERENCES public.places(place_id);


--
-- TOC entry 4877 (class 2606 OID 16439)
-- Name: countries countries_continent_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.countries
    ADD CONSTRAINT countries_continent_id_fkey FOREIGN KEY (continent_id) REFERENCES public.continents(continent_id);


--
-- TOC entry 4878 (class 2606 OID 16434)
-- Name: countries countries_place_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.countries
    ADD CONSTRAINT countries_place_id_fkey FOREIGN KEY (place_id) REFERENCES public.places(place_id);


--
-- TOC entry 4891 (class 2606 OID 16588)
-- Name: favorites favorites_place_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.favorites
    ADD CONSTRAINT favorites_place_id_fkey FOREIGN KEY (place_id) REFERENCES public.places(place_id);


--
-- TOC entry 4892 (class 2606 OID 16583)
-- Name: favorites favorites_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.favorites
    ADD CONSTRAINT favorites_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id);


--
-- TOC entry 4893 (class 2606 OID 16631)
-- Name: favorites favorites_visit_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.favorites
    ADD CONSTRAINT favorites_visit_fkey FOREIGN KEY (user_id, place_id) REFERENCES public.visits(user_id, place_id) ON DELETE CASCADE;


--
-- TOC entry 4881 (class 2606 OID 16478)
-- Name: landmarks landmarks_city_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.landmarks
    ADD CONSTRAINT landmarks_city_id_fkey FOREIGN KEY (city_id) REFERENCES public.cities(place_id);


--
-- TOC entry 4882 (class 2606 OID 16473)
-- Name: landmarks landmarks_place_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.landmarks
    ADD CONSTRAINT landmarks_place_id_fkey FOREIGN KEY (place_id) REFERENCES public.places(place_id);


--
-- TOC entry 4883 (class 2606 OID 16483)
-- Name: landmarks landmarks_type_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.landmarks
    ADD CONSTRAINT landmarks_type_id_fkey FOREIGN KEY (type_id) REFERENCES public.landmark_types(type_id);


--
-- TOC entry 4876 (class 2606 OID 16422)
-- Name: places places_created_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.places
    ADD CONSTRAINT places_created_by_fkey FOREIGN KEY (created_by) REFERENCES public.users(user_id);


--
-- TOC entry 4890 (class 2606 OID 16572)
-- Name: profiles profiles_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id);


--
-- TOC entry 4888 (class 2606 OID 16560)
-- Name: ratings ratings_criterion_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ratings
    ADD CONSTRAINT ratings_criterion_id_fkey FOREIGN KEY (criterion_id) REFERENCES public.rating_criteria(criterion_id);


--
-- TOC entry 4889 (class 2606 OID 16621)
-- Name: ratings ratings_review_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ratings
    ADD CONSTRAINT ratings_review_id_fkey FOREIGN KEY (review_id) REFERENCES public.reviews(review_id) ON DELETE CASCADE;


--
-- TOC entry 4887 (class 2606 OID 16626)
-- Name: reviews reviews_visit_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reviews
    ADD CONSTRAINT reviews_visit_id_fkey FOREIGN KEY (visit_id) REFERENCES public.visits(visit_id) ON DELETE CASCADE;


--
-- TOC entry 4884 (class 2606 OID 16513)
-- Name: visits visits_place_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.visits
    ADD CONSTRAINT visits_place_id_fkey FOREIGN KEY (place_id) REFERENCES public.places(place_id);


--
-- TOC entry 4885 (class 2606 OID 16518)
-- Name: visits visits_purpose_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.visits
    ADD CONSTRAINT visits_purpose_id_fkey FOREIGN KEY (purpose_id) REFERENCES public.visit_purposes(purpose_id);


--
-- TOC entry 4886 (class 2606 OID 16508)
-- Name: visits visits_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.visits
    ADD CONSTRAINT visits_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id);


--
-- TOC entry 4894 (class 2606 OID 16604)
-- Name: wishlist wishlist_place_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wishlist
    ADD CONSTRAINT wishlist_place_id_fkey FOREIGN KEY (place_id) REFERENCES public.places(place_id);


--
-- TOC entry 4895 (class 2606 OID 16599)
-- Name: wishlist wishlist_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wishlist
    ADD CONSTRAINT wishlist_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(user_id);


-- Completed on 2026-12-07 09:24:01

--
-- PostgreSQL database dump complete
--

\unrestrict Up2OlgGPxXji7v9A83rVkVd9RcF1RS1yy4BTw0Uyv9xHUFNwBEigtV6fSxKVy15

