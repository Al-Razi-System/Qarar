import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, expect, it, vi } from "vitest";
import { TypedTopicCreator } from "./typed-topic-creator";
afterEach(() => { vi.unstubAllGlobals(); window.localStorage.clear(); window.history.replaceState(null, "", "/admin/topics/new"); });
it("explains an empty submission scope after loading", async()=>{
  vi.stubGlobal("fetch",vi.fn(async()=>Response.json({data:{governance_units:[]}})));
  render(<TypedTopicCreator/>);
  expect(await screen.findByText("لا توجد مجالس نشطة متاحة للتقديم. تحقق من تفعيل المجلس واكتمال متطلباته، أو اطلب من مسؤول النظام مراجعة نطاق تقديمك.")).toBeVisible();
});
it("freezes an uncertain creation and retries the same request without duplicate identity",async()=>{
  const fetchMock=vi.fn(async(url:string,options?:RequestInit)=>{
    if(options?.method==="POST"){const body=JSON.parse(String(options.body));return Response.json({data:body.action==="save_draft"?{request_id:body.requestId,files:[]}:{} });}
    return Response.json({data:url.includes("versionId")?{steps:[{name_ar:"مجلس القسم"}]}:url.includes("unitId")?[{topic_type_version_id:"v1",topic_type_name_ar:"خطة الاختبارات"}]:{governance_units:[{id:"u1",name_ar:"مجلس القسم"}]}});
  });vi.stubGlobal("fetch",fetchMock);render(<TypedTopicCreator/>);
  await screen.findByRole("option",{name:"مجلس القسم"});await userEvent.selectOptions(screen.getByLabelText("المجلس"),"u1");
  await screen.findByRole("option",{name:"خطة الاختبارات"});await userEvent.selectOptions(screen.getByLabelText("تصنيف الموضوع"),"v1");
  await screen.findByText("مسار الموضوع");await userEvent.type(screen.getByLabelText("تفاصيل الموضوع"),"تفاصيل طلب واضحة للمجلس");
  await userEvent.click(screen.getByRole("button",{name:"تقديم الموضوع"}));
  expect(fetchMock.mock.calls.filter(([,options])=>options?.method==="POST")).toHaveLength(0);
  await userEvent.click(screen.getByRole("button",{name:"تأكيد تقديم الموضوع"}));
  await waitFor(()=>expect(screen.getByLabelText("عنوان الموضوع")).toBeDisabled());
  await userEvent.click(screen.getByRole("button",{name:"التحقق من التقديم"}));
  const posts=fetchMock.mock.calls.filter(([,options])=>options?.method==="POST");expect(posts).toHaveLength(4);expect(posts[0][1]?.body).toBe(posts[2][1]?.body);expect(posts[1][1]?.body).toBe(posts[3][1]?.body);
});
it("uploads required files before final submission and exposes prior completion only with a valid route",async()=>{
  const sequence:string[]=[];
  vi.stubGlobal("fetch",vi.fn(async(url:string,options?:RequestInit)=>{
    if(options?.method==="POST"){
      if(options.body instanceof FormData){sequence.push("upload");return Response.json({data:{id:options.body.get("fileId")}});}
      const body=JSON.parse(String(options.body));sequence.push(body.action);return Response.json({data:body.action==="save_draft"?{request_id:body.requestId,files:[]}:{topic_id:"t1",topic_no:"TOP-2026-000001"}});
    }
    return Response.json({data:url.includes("versionId")?{steps:[{name_ar:"مجلس القسم"},{name_ar:"مجلس الكلية"}],can_resume:true,prior_steps:[{template_step_id:"s1",name_ar:"مجلس القسم"},{template_step_id:"s2",name_ar:"مجلس الكلية"}],authoring:{required_attachment_count:2}}:url.includes("unitId")?[{topic_type_version_id:"v1",topic_type_name_ar:"خطة الاختبارات"}]:{governance_units:[{id:"u1",name_ar:"مجلس القسم"}]}});
  }));render(<TypedTopicCreator/>);
  await screen.findByRole("option",{name:"مجلس القسم"});await userEvent.selectOptions(screen.getByLabelText("المجلس"),"u1");await screen.findByRole("option",{name:"خطة الاختبارات"});await userEvent.selectOptions(screen.getByLabelText("تصنيف الموضوع"),"v1");
  await screen.findByText("مسار الموضوع");expect(screen.getByLabelText("استكمال مسار سابق")).toBeEnabled();
  await userEvent.type(screen.getByLabelText("تفاصيل الموضوع"),"تفاصيل واضحة للموضوع والمرفقات");
  expect(screen.getByRole("button",{name:"تقديم الموضوع"})).toBeDisabled();
  await userEvent.upload(screen.getByLabelText("مرفقات الموضوع"),[new File(["first"],"first.pdf",{type:"application/pdf"}),new File(["second"],"second.pdf",{type:"application/pdf"})]);
  await userEvent.type(screen.getByLabelText("اسم المرفق first.pdf (اختياري)"),"خطة الاختبارات المعتمدة");
  await userEvent.click(screen.getByRole("button",{name:"تقديم الموضوع"}));
  expect(screen.getByRole("dialog",{name:"تأكيد تقديم الموضوع"})).toBeVisible();
  await userEvent.click(screen.getByRole("button",{name:"تأكيد تقديم الموضوع"}));await screen.findByRole("heading",{name:"تم تقديم الموضوع"});expect(sequence).toEqual(["save_draft","upload","upload","submit"]);
  const upload=vi.mocked(fetch).mock.calls.find(([,options])=>options?.body instanceof FormData)?.[1]?.body as FormData;
  expect(upload.get("displayName")).toBe("خطة الاختبارات المعتمدة");
  expect(screen.queryByLabelText("اختيار مرفق")).not.toBeInTheDocument();
});
it("selects the council first and requires successful route preparation before submitting", async () => {
  vi.stubGlobal("fetch", vi.fn(async (url: string) => ({ ok: true, json: async () => ({ data: url.includes("versionId") ? { steps: [{ name_ar: "مجلس القسم" }], authoring: { required_attachment_count: 2, submission_instructions: "أرفق خطة الاختبارات", discussion_instructions: "تعليمات خاصة بالمناقشة" } } : url.includes("unitId") ? [{ topic_type_version_id: "v1", topic_type_name_ar: "خطة الاختبارات" }] : { governance_units: [{ id: "u1", name_ar: "مجلس القسم" }] } }) })));
  render(<TypedTopicCreator/>);
  expect(screen.getByRole("button", { name: "تقديم الموضوع" })).toBeDisabled();
  await screen.findByRole("option", { name: "مجلس القسم" });
  await userEvent.selectOptions(screen.getByLabelText("المجلس"), "u1");
  await screen.findByRole("option", { name: "خطة الاختبارات" });
  await userEvent.selectOptions(screen.getByLabelText("تصنيف الموضوع"), "v1");
  expect(await screen.findByText("المرفقات المطلوبة: 2 على الأقل، تُرفع قبل تقديم الموضوع.")).toBeInTheDocument();
  expect(screen.getByRole("region", { name: "تعليمات التقديم" })).toHaveTextContent("أرفق خطة الاختبارات");
  expect(screen.queryByText("تعليمات خاصة بالمناقشة")).not.toBeInTheDocument();
  const instructions = screen.getByText("تعليمات التقديم").closest("details");
  expect(instructions).toHaveAttribute("open");
  await userEvent.click(screen.getByText("تعليمات التقديم"));
  expect(instructions).not.toHaveAttribute("open");
  expect(screen.getByRole("button", { name: "تقديم الموضوع" })).toBeDisabled();
});
it("saves an editable draft without submitting it and reuses its identity", async () => {
  const actions:string[]=[];
  vi.stubGlobal("fetch",vi.fn(async(url:string,options?:RequestInit)=>{
    if(options?.method==="POST"){
      const body=options.body instanceof FormData?null:JSON.parse(String(options.body));
      if(body)actions.push(body.action);
      return Response.json({data:body?.action==="save_draft"?{request_id:body.requestId,status:"draft",files:[]}:{request_id:body?.requestId,files:[]}});
    }
    return Response.json({data:url.includes("versionId")?{steps:[{name_ar:"مجلس القسم"}]}:url.includes("unitId")?[{topic_type_version_id:"v1",topic_type_name_ar:"خطة الاختبارات"}]:{governance_units:[{id:"u1",name_ar:"مجلس القسم"}]}});
  }));
  render(<TypedTopicCreator/>);
  await screen.findByRole("option",{name:"مجلس القسم"});await userEvent.selectOptions(screen.getByLabelText("المجلس"),"u1");
  await screen.findByRole("option",{name:"خطة الاختبارات"});await userEvent.selectOptions(screen.getByLabelText("تصنيف الموضوع"),"v1");
  await screen.findByText("مسار الموضوع");await userEvent.type(screen.getByLabelText("تفاصيل الموضوع"),"تفاصيل طلب واضحة للمجلس");
  await userEvent.click(screen.getByRole("button",{name:"حفظ كمسودة"}));
  expect(await screen.findByText("حُفظت المسودة ويمكنك العودة إليها لاحقًا.")).toBeVisible();
  expect(actions).toEqual(["save_draft"]);
  expect(screen.queryByRole("dialog",{name:"تأكيد تقديم الموضوع"})).not.toBeInTheDocument();
});

it("prefills a topic the council returned and links the new topic to it after submission", async () => {
  const contracts: string[] = [];
  vi.stubGlobal("fetch", vi.fn(async (url: string, options?: RequestInit) => {
    if (url === "/api/admin/topics") {
      const body = JSON.parse(String(options?.body)); contracts.push(body.contract);
      if (body.contract === "get_topic_origin_return_v2") return Response.json({ data: { returned: true, can_resubmit: true, reason: "مخالف لشروط اعتماد البرامج", returned_from_unit_name_ar: "مجلس الجامعة", replaced_by_topic_no: null, prefill: { title: "طلب اعتماد برنامج دراسي", description: "تفاصيل الطلب كما قُدّم أول مرة", unit_id: "u1", topic_type_version_id: "v1" } } });
      return Response.json({ data: { returned_topic_id: "old", new_topic_id: "t9" } });
    }
    if (options?.method === "POST") {
      const body = JSON.parse(String(options.body));
      return Response.json({ data: body.action === "save_draft" ? { request_id: body.requestId, files: [] } : { topic_id: "t9", topic_no: "TOP-2026-000009" } });
    }
    return Response.json({ data: url.includes("versionId") ? { steps: [{ name_ar: "مجلس القسم" }], authoring: { required_attachment_count: 0 } } : url.includes("unitId") ? [{ topic_type_version_id: "v1", topic_type_name_ar: "اعتماد برنامج" }] : { governance_units: [{ id: "u1", name_ar: "مجلس القسم" }] } });
  }));
  render(<TypedTopicCreator replacesTopicId="old" />);
  expect(await screen.findByText(/تقدّمه بديلاً عن موضوع أعاده مجلس الجامعة للسبب: مخالف لشروط اعتماد البرامج/)).toBeInTheDocument();
  await waitFor(() => expect(screen.getByLabelText("عنوان الموضوع")).toHaveValue("طلب اعتماد برنامج دراسي"));
  expect(screen.getByLabelText("تفاصيل الموضوع")).toHaveValue("تفاصيل الطلب كما قُدّم أول مرة");
  await screen.findByText("مسار الموضوع");
  await userEvent.click(screen.getByRole("button", { name: "تقديم الموضوع" }));
  await userEvent.click(screen.getByRole("button", { name: "تأكيد تقديم الموضوع" }));
  expect(await screen.findByText("رُبط بالموضوع المُعاد، ويظهر في كليهما أنه بديل عنه.")).toBeInTheDocument();
  expect(contracts).toEqual(["get_topic_origin_return_v2", "link_replacement_topic_v2"]);
});

/** A small server: drafts live in a map, so the tests see what a submitter would find after each step. */
function draftServer(initial: Record<string, { title: string; files?: { id: string; file_name: string }[] }> = {}) {
  const drafts = new Map(Object.entries(initial).map(([id, draft]) => [id, { status: "draft", result: null as null | { topic_id: string; topic_no: string }, input: { title: draft.title, description: "تفاصيل محفوظة للمجلس", unitId: "u1", versionId: "v1", evidence: [] }, files: (draft.files ?? []).map((file) => ({ ...file, file_size_bytes: 10 })) }]));
  const control = { refuse: "" as string, loseSubmitAnswer: false, submits: 0, drafts };
  const refusal = (message: string, status = 422) => Response.json({ error: { message } }, { status });
  vi.stubGlobal("fetch", vi.fn(async (raw: string, options?: RequestInit) => {
    const url = new URL(raw, "http://localhost"); const id = url.searchParams.get("draftId") ?? url.searchParams.get("submissionId") ?? "";
    if (options?.method === "DELETE") {
      const fileId = url.searchParams.get("fileId");
      if (fileId) { const draft = drafts.get(id)!; draft.files = draft.files.filter((file) => file.id !== fileId); return Response.json({ data: { id: fileId } }); }
      drafts.delete(id); return Response.json({ data: { request_id: id } });
    }
    if (options?.body instanceof FormData) {
      const file = options.body.get("file") as File;
      if (file.name === control.refuse) return refusal(`تعذر فحص الملف «${file.name}» كاملًا`);
      drafts.get(String(options.body.get("submissionId")))!.files.push({ id: String(options.body.get("fileId")), file_name: file.name, file_size_bytes: file.size });
      return Response.json({ data: { id: options.body.get("fileId") } });
    }
    if (options?.method === "POST") {
      const body = JSON.parse(String(options.body)); const known = drafts.get(body.requestId);
      if (body.action === "submit") {
        control.submits += 1; known!.status = "submitted"; known!.result = { topic_id: "t1", topic_no: "TOP-2026-000090" };
        if (control.loseSubmitAnswer) { control.loseSubmitAnswer = false; throw new TypeError("network"); }
        return Response.json({ data: known!.result });
      }
      if (known?.status === "submitted") return refusal("تم تقديم هذا الموضوع بالفعل", 409);
      drafts.set(body.requestId, { status: "draft", result: null, files: known?.files ?? [], input: { title: body.title, description: body.description, unitId: body.unitId, versionId: body.versionId, evidence: [] } });
      return Response.json({ data: { request_id: body.requestId, files: known?.files ?? [] } });
    }
    if (url.searchParams.has("drafts")) return Response.json({ data: [...drafts].filter(([, draft]) => draft.status === "draft").map(([key, draft]) => ({ request_id: key, title: draft.input.title, unit_name_ar: "مجلس الجامعة", file_count: draft.files.length, updated_at: "2026-12-27T17:51:00Z" })) });
    if (id) { const draft = drafts.get(id); return draft ? Response.json({ data: { request_id: id, ...draft } }) : refusal("المسودة غير موجودة", 400); }
    return Response.json({ data: url.searchParams.has("versionId") ? { steps: [{ name_ar: "مجلس الجامعة" }], authoring: { required_attachment_count: 1 } } : url.searchParams.has("unitId") ? [{ topic_type_version_id: "v1", topic_type_name_ar: "متابعة سير الدراسة" }] : { governance_units: [{ id: "u1", name_ar: "مجلس الجامعة" }] } });
  }));
  return control;
}
async function fillNewTopic() {
  await screen.findByRole("option", { name: "مجلس الجامعة" }); await userEvent.selectOptions(screen.getByLabelText("المجلس"), "u1");
  await screen.findByRole("option", { name: "متابعة سير الدراسة" }); await userEvent.selectOptions(screen.getByLabelText("تصنيف الموضوع"), "v1");
  await screen.findByText("مسار الموضوع"); await userEvent.type(screen.getByLabelText("تفاصيل الموضوع"), "تفاصيل طلب واضحة للمجلس");
}
const pdf = (name: string) => new File([name], name, { type: "application/pdf" });
const A = "aaaaaaaa-0000-4000-8000-000000000001";

it("opens an empty form although a draft with files exists, and lists that draft", async () => {
  window.localStorage.setItem("qarar.typed-topic.active-draft", A);
  draftServer({ [A]: { title: "التقرير الشهري للكليات", files: [{ id: "f1", file_name: "تقرير.pdf" }] } });
  render(<TypedTopicCreator />);
  expect(await screen.findByRole("button", { name: "متابعة المسودة التقرير الشهري للكليات" })).toBeEnabled();
  await waitFor(() => expect(screen.getByLabelText("المجلس")).toBeEnabled());
  expect(screen.getByLabelText("عنوان الموضوع")).toHaveValue("");
});
it("opens a draft with its council and classification shown, unlocks them once its file is deleted, and starts a new topic", async () => {
  const server = draftServer({ [A]: { title: "التقرير الشهري للكليات", files: [{ id: "f1", file_name: "تقرير.pdf" }] } });
  render(<TypedTopicCreator initialDraftId={A} />);
  expect(await screen.findByDisplayValue("التقرير الشهري للكليات")).toBeVisible();
  await waitFor(() => expect(screen.getByLabelText("المجلس")).toHaveDisplayValue("مجلس الجامعة"));
  await waitFor(() => expect(screen.getByLabelText("تصنيف الموضوع")).toHaveDisplayValue("متابعة سير الدراسة"));
  expect(screen.getByLabelText("المجلس")).toBeDisabled();
  await userEvent.click(await screen.findByRole("button", { name: "حذف تقرير.pdf من المسودة" }));
  await waitFor(() => expect(screen.getByLabelText("المجلس")).toBeEnabled());
  await userEvent.click(screen.getByRole("button", { name: "موضوع جديد" }));
  await waitFor(() => expect(screen.getByLabelText("المجلس")).toBeEnabled());
  expect(screen.getByLabelText("عنوان الموضوع")).toHaveValue("");
  expect(server.drafts.has(A)).toBe(true);
});
it("keeps one draft and its stored files when a file is refused, and submits after that file is removed", async () => {
  const server = draftServer(); server.refuse = "كبير.pdf";
  render(<TypedTopicCreator />); await fillNewTopic();
  await userEvent.upload(screen.getByLabelText("مرفقات الموضوع"), [pdf("سليم.pdf"), pdf("كبير.pdf")]);
  for (let attempt = 0; attempt < 2; attempt += 1) {
    await userEvent.click(screen.getByRole("button", { name: "تقديم الموضوع" })); await userEvent.click(screen.getByRole("button", { name: "تأكيد تقديم الموضوع" }));
    expect(await screen.findByText(/تعذر فحص الملف «كبير.pdf»/)).toBeVisible();
    await waitFor(() => expect(screen.getByRole("button", { name: "تقديم الموضوع" })).toBeEnabled());
  }
  expect(server.drafts.size).toBe(1); expect([...server.drafts.values()][0].files.map((file) => file.file_name)).toEqual(["سليم.pdf"]);
  await userEvent.click(screen.getByRole("button", { name: "إزالة كبير.pdf" }));
  await userEvent.click(screen.getByRole("button", { name: "تقديم الموضوع" })); await userEvent.click(screen.getByRole("button", { name: "تأكيد تقديم الموضوع" }));
  expect(await screen.findByText("TOP-2026-000090")).toBeVisible();
});
it("finds a topic whose submission answer was lost instead of sending it twice", async () => {
  const server = draftServer(); server.loseSubmitAnswer = true;
  render(<TypedTopicCreator />); await fillNewTopic(); await userEvent.upload(screen.getByLabelText("مرفقات الموضوع"), pdf("سليم.pdf"));
  await userEvent.click(screen.getByRole("button", { name: "تقديم الموضوع" })); await userEvent.click(screen.getByRole("button", { name: "تأكيد تقديم الموضوع" }));
  await userEvent.click(await screen.findByRole("button", { name: "التحقق من التقديم" }));
  expect(await screen.findByText("TOP-2026-000090")).toBeVisible(); expect(server.submits).toBe(1);
});
it("asks before unsaved writing is left, and deletes a draft only after confirmation", async () => {
  const server = draftServer({ [A]: { title: "مسودة قديمة" } });
  render(<TypedTopicCreator />); await fillNewTopic();
  await userEvent.click(screen.getByRole("button", { name: "متابعة المسودة مسودة قديمة" }));
  expect(screen.getByRole("dialog", { name: "تغييرات لم تُحفظ" })).toBeVisible();
  await userEvent.click(screen.getByRole("button", { name: "البقاء هنا" }));
  expect(screen.getByLabelText("تفاصيل الموضوع")).toHaveValue("تفاصيل طلب واضحة للمجلس");
  await userEvent.click(screen.getByRole("button", { name: "حذف المسودة مسودة قديمة" })); expect(server.drafts.has(A)).toBe(true);
  await userEvent.click(screen.getByRole("button", { name: "حذف المسودة" }));
  await waitFor(() => expect(server.drafts.has(A)).toBe(false));
  expect(screen.queryByRole("button", { name: "متابعة المسودة مسودة قديمة" })).not.toBeInTheDocument();
});
