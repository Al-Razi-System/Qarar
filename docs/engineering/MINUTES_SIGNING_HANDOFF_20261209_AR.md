# تسليم: توقيع المحضر وإعادته واعتماده (9 ديسمبر 2026)

هذا الملف لجلسة عمل جديدة تكمل ما بدأ هنا. اقرأ قبل البدء `AGENTS.md` في جذر المستودع، و`docs/design/HANDOFF_AR.md` (قسم «9 ديسمبر»).

## السياق
أول اجتماع فعلي لمجلس الجامعة (MTG-2026-000002، 7 ديسمبر 2026) كشف ثلاث حاجات:
1. تعديل محضر أُرسل للتوقيع وفيه نقص.
2. محضر لا يُعتمد ما لم يوقّع كل الحاضرين، فيتعطل اعتماد القرارات وتنفيذ تكليفاتها.
3. أغلب الأعضاء طلبوا حفظ توقيعهم لاستخدامه بنقرة.

قاعدة الاعتماد في مجلس الجامعة `all_present_members`، وحالة المحضر عند كتابة هذا الملف: بانتظار التوقيعات، وقّع 5 من 13.

## ما أُنجز: البند 1 (طلب الإعادة والسحب)
قرار المالك: «إعادة» طلب مسبب يقرره رئيس المجلس، والرئيس أو المقرر يسحبان المحضر للتعديل، ولا تُحذف التوقيعات.

| الجزء | المسار |
|---|---|
| الترحيل (مطبّق على قاعدة التطوير) | `supabase/migrations/20261208010000_minutes_return_request_to_chair.sql` |
| خريطة الأثر | `docs/engineering/impact/MINUTES_RETURN_REQUEST_TO_CHAIR_20261208_AR.md` |
| اختبار قاعدة البيانات | `supabase/tests/database/185_minutes_return_request_to_chair_test.sql` (30 حالة) |
| اختبارات عُدّلت | `88_minutes_return_test.sql` (الإعادة تمر بقرار الرئيس)، `13_modular_architecture_test.sql` (142 كياناً) |
| الواجهة | `apps/dashboard/src/features/meetings/ui/meeting-minutes-workspace.tsx` وأبواه `meeting-closure-room.tsx` و`meetings-workspace.tsx` |
| العقود | `api_v2.request_minutes_return_v2`، `decide_minutes_return_request_v2`، `withdraw_minutes_for_edit_v2`؛ ومسار `return` في `api_v1.respond_meeting_minutes_approval` صار ينشئ طلباً |
| الجداول الجديدة | `qarar_minutes.minute_return_requests`، `minute_versions`، `minute_version_approvals` |

السلوك:
- كل موقّع (وقّع أو لا) يرسل «طلب إعادة» بسبب. لا يتغير المحضر حتى يقرر الرئيس. بقية الموقّعين يرون أن طلباً قيد النظر.
- الرئيس (`council_chair` في وحدة الاجتماع) يقبل أو يرفض بسبب. المقرر لا يقرر.
- القبول، أو سحب الرئيس أو المقرر، يؤرشف النسخة وتوقيعاتها، ويجعل نصها المسودة، ويعيد الاجتماع إلى «بانتظار المحضر»، ويسقط الطلبات المعلّقة الأخرى.
- الإشعارات داخل التطبيق فقط عبر `qarar_governance.push_user_notification` (لا واتساب).

## المتبقي

### البند 2: التوقيع المحفوظ (قرار المالك موجود)
- يحفظ المستخدم توقيعه في «حسابي» (`apps/dashboard/src/app/(dashboard)/admin/account`)، رسماً أو صورة، ويغيّره أو يحذفه.
- داخل مربع التوقيع زر «استخدام توقيعي المحفوظ» يضع التوقيع في المربع ليراه، ثم «توقيع ومصادقة» كالمعتاد. لا يُملأ المربع تلقائياً.
- إن لم يوجد توقيع محفوظ ووقّع يدوياً: بعد نجاح المصادقة يُقترح «احفظ هذا التوقيع لاستخدامه لاحقاً». وإن وُجد ووقّع يدوياً بتوقيع مختلف: يُقترح «تحديث توقيعك المحفوظ».
- لا يُطلب تأكيد هوية إضافي الآن (قرار المالك: يُلغى شرط عمر الجلسة مؤقتاً).
- كل محضر يحتفظ بنسخة التوقيع التي استُخدمت فيه؛ تغيير التوقيع المحفوظ لا يغيّر محضراً قديماً. التوقيع يبقى مربوطاً بالمستخدم وبصمة النص كما في `qarar_minutes.sign_meeting_minutes_approval` (الذي يستقبل `signature_strokes`).
- نقاط اللمس: `SignaturePad` في `meeting-minutes-workspace.tsx`، `sign_meeting_minutes_approval`، وتوقيع المحاضر المصححة `api_v2.sign_corrected_minutes_v2` و`topic-corrections-panel.tsx`، وعرض التوقيع في PDF `apps/dashboard/src/features/meetings/pdf/meeting-minutes-document.tsx`.
- قرار تصميم مقترح: جدول للتوقيع المحفوظ في وحدة `iam` (أو `minutes`) بحقل `signature_strokes` بنفس صيغة المربع، بحدّ حجم 150000 كما في التوقيع.

### البند 3: الاعتماد قبل اكتمال التوقيعات (قرار المالك موجود)
- صلاحية مباشرة لرئيس المجلس، لا طلب إغلاق، ولا إغلاق مؤقت: الاعتماد نهائي لأن القرارات والتكليفات تُصدر عنده.
- الشروط: وقّع الرئيس والمقرر، ووقّع **نصف الحاضرين على الأقل** (قرار المالك)، وسبب مكتوب، ولا طلب إعادة معلّقاً.
- الأثر: المحضر `approved` والاجتماع `closed` (نفس آثار اكتمال التوقيع في `respond_meeting_minutes_approval` و`sign_meeting_minutes_approval`، ومنها مشغّل `approve_decisions_with_minutes`)، تسجيل تدقيق كإجراء استثنائي، إشعار من لم يوقّع.
- غير الموقّعين يظهرون في المحضر وفي PDF بعبارة «لم يوقّع حتى تاريخ الاعتماد».
- التوقيع المتأخر يبقى ممكناً ويُضاف للسجل دون تغيير الاعتماد؛ يلزم تعديل `sign_meeting_minutes_approval` الذي يرفض اليوم إن لم يكن المحضر `ready_for_approval`.
- تذكير غير الموقّعين يبقى (يُبنى أو يُربط بنظام التذكير القائم).
- اقتُرح جعل القاعدة قابلة للضبط لكل مجلس (`governance_units.minute_approval_rule`)؛ يلزم سؤال المالك عن صيغة الضبط قبل بنائه.
- يتأثر عرض «اكتمل الاجتماع» في `CompletionPanel` وملف PDF والصفحة الرئيسية (`home_signatures_v2`، `member_approvals_v2` في `qarar_minutes`).

### أعمال تشغيلية معلّقة
- **سجل الترحيلات:** الترحيلات `20261206200000` إلى `20261206230000` مطبّقة على قاعدة التطوير بلا صفوف في `qarar_internal.applied_migrations`. أضف صفوفها (بعد التحقق من مطابقة المصدر) قبل أي نشر.
- **اختبار فاشل قديم:** `supabase/tests/database/105_meeting_decisions_minutes_test.sql` الحالة 22 «the minutes number each decision» فاشلة قبل هذه الدفعة؛ لم تُفحص.
- **الرفع إلى GitHub:** الفرع `codex/cross-council-return-20261027` غير مرفوع. نُظّف من ذاكرة البناء (`apps/dashboard/.next-remote-dev`)، والنسخة السابقة في الفرع `backup/before-cache-cleanup-20261208`. الفرعان `claude/sad-ishizaka-20715e` و`claude/recursing-yalow-173fbf` ما زالا يحملان ملفاً بحجم 124 MB في تاريخهما؛ لا يُرفعان قبل تنظيفهما.
- **حدود معروفة في البند 1:** نائب الرئيس الذي يرأس الجلسة لا يقرر الطلبات؛ وصاحب الطلب لا يسحب طلبه بعد تقديمه.
- **نص إنجليزي في PDF المحضر:** عبارة "Verification code" تخالف قاعدة عدم عرض نص إنجليزي.

## طريقة العمل على قاعدة التطوير
- النسخة الاحتياطية قبل كل ترحيل في `backups/` (آخرها `dev-before-20261209-minutes-return-requests.dump`).
- تطبيق الترحيل: إزالة `begin/commit` ثم تمريره مع صف السجل `qarar_internal.applied_migrations(version, checksum_sha256)` حيث `version` = اسم الملف دون `.sql`، عبر `psql -U supabase_admin --single-transaction -v ON_ERROR_STOP=1` داخل الحاوية `qarar-dev-supabase-db`.
- اختبار ترحيل غير مطبّق: تشغيل الترحيل والاختبار في معاملة واحدة تُلغى في نهايتها (`rollback`).
- devqarar يعمل بنسخة الإنتاج؛ لإعادة النشر:
  `docker compose -f docker-compose.remote-dev.yml --env-file supabase/docker/.env.remote-dev --env-file .env.dashboard up -d --build dashboard-dev`
- قاعدة التطوير هي التي يستخدمها المجلس فعلياً الآن؛ لا تشغّل حزم اختبارات ثقيلة عليها أثناء استخدامهم، ولا تعدّل بياناتهم.
