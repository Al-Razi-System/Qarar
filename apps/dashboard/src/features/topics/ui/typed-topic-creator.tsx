"use client";
import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { Card } from "@/shared/ui/card";
import { Button } from "@/shared/ui/button";
import { InlineMessage } from "@/shared/ui/inline-message";
import { InstructionContent } from "@/shared/content/instruction-content";
import { Dialog } from "@/shared/ui/dialog";
const field = "mt-2 min-h-12 w-full rounded-q-control border border-q-border bg-q-surface px-4 py-3 text-q-ui text-q-text outline-none focus:border-q-primary focus:ring-2 focus:ring-q-primary disabled:bg-q-surface-2";
type Choice = { topic_type_version_id: string; topic_type_name_ar: string };
type Preview = { steps: { name_ar: string }[]; can_resume?: boolean; prior_steps?: {template_step_id:string;name_ar:string}[]; authoring?: { required_attachment_count?: number; submission_instructions?: string } };
type PickedFile={id:string;file:File;evidenceIndex?:number;displayName:string};
type SavedFile={id:string;file_name:string;display_name?:string|null;file_size_bytes:number;evidence_index?:number|null};
type Evidence={template_step_id:string;meeting_date:string;meeting_reference:string;decision_type:string;decision_text:string;bypass_reason:string};
type DraftInput={title:string;description:string;unitId:string;versionId:string;evidence?:Evidence[]};
type Draft={request_id:string;status:string;input:DraftInput;result?:{topic_id:string;topic_no:string}|null;files:SavedFile[]};
type DraftSummary={request_id:string;title:string|null;unit_name_ar:string|null;file_count:number;updated_at:string};
type Leaving={kind:"new"}|{kind:"open";id:string};
/** Drafts used to be reachable only through this browser key, which reopened the last one every time. */
const LEGACY_DRAFT_KEY="qarar.typed-topic.active-draft";
const draftTime=new Intl.DateTimeFormat("ar-SA-u-ca-gregory-nu-latn",{dateStyle:"medium",timeStyle:"short"});
class SubmissionFailure extends Error { constructor(message:string,readonly confirmed:boolean){super(message);} }
async function read<T>(url: string, signal: AbortSignal): Promise<T> {
  const response = await fetch(url, { cache: "no-store", signal }); const value = await response.json();
  if (!response.ok || value?.data == null) throw new Error(value?.error?.message ?? "تعذر تحميل البيانات."); return value.data;
}
/** One of the caller's drafts, or null when the server says there is none; a lost connection or an ended session throws. */
async function fetchDraft(id:string,signal?:AbortSignal):Promise<Draft|null>{
  const response=await fetch(`/api/admin/typed-topics?draftId=${id}`,{cache:"no-store",signal});const value=await response.json().catch(()=>null);
  if(response.status===400||response.status===404)return null;
  if(!response.ok||!value?.data)throw new Error(value?.error?.message??"تعذر فتح المسودة. أعد المحاولة.");
  return value.data as Draft;
}
/** The address keeps the open draft, so a refresh returns to it and «إنشاء موضوع» always starts empty. */
function rememberDraft(id:string|null){
  const url=new URL(window.location.href);if(id)url.searchParams.set("draft",id);else url.searchParams.delete("draft");
  window.history.replaceState(window.history.state,"",url);
}
const inputText=(input:DraftInput)=>JSON.stringify({title:input.title.trim(),description:input.description.trim(),unitId:input.unitId,versionId:input.versionId,evidence:input.evidence??[]});
type ReplacedTopic={can_resubmit:boolean;reason:string|null;returned_from_unit_name_ar:string|null;replaced_by_topic_no:string|null;prefill:{title:string;description:string|null;unit_id:string|null;topic_type_version_id:string|null}|null};
async function topicRpc<T>(contract:string,params:Record<string,unknown>){
  const response=await fetch("/api/admin/topics",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({contract,params})});
  const payload=await response.json().catch(()=>null);
  if(!response.ok)throw new Error(payload?.error?.message??"تعذر تنفيذ العملية.");
  return payload?.data as T;
}

export function TypedTopicCreator({replacesTopicId,initialDraftId}:{replacesTopicId?:string;initialDraftId?:string}={}) {
  const [units, setUnits] = useState<{ id: string; name_ar: string }[]>([]);
  const [unit, setUnit] = useState(""); const [types, setTypes] = useState<Choice[]>([]); const [version, setVersion] = useState("");
  const [preview, setPreview] = useState<Preview | null>(null); const [title, setTitle] = useState(""); const [description, setDescription] = useState("");
  const [loading, setLoading] = useState(true); const [pending, setPending] = useState(false); const [error, setError] = useState(""); const [attempt, setAttempt] = useState(0);
  const [created, setCreated] = useState<{ topic_id: string; topic_no: string } | null>(null);
  const busy = useRef(false); const receipt = useRef<{ input: string; id: string } | null>(null);
  const [uncertain,setUncertain]=useState(false);
  const [files,setFiles]=useState<PickedFile[]>([]);const [savedFiles,setSavedFiles]=useState<SavedFile[]>([]);const [resume,setResume]=useState(false);const [evidence,setEvidence]=useState<Evidence[]>([]);const [progress,setProgress]=useState("");
  const [draftNotice,setDraftNotice]=useState("");
  const [drafts,setDrafts]=useState<DraftSummary[]>([]);const [draftsError,setDraftsError]=useState("");const [draftsAttempt,setDraftsAttempt]=useState(0);
  const [draftId,setDraftId]=useState<string|null>(null);const [savedInput,setSavedInput]=useState<string|null>(null);
  const [leaving,setLeaving]=useState<Leaving|null>(null);const [deleting,setDeleting]=useState<DraftSummary|null>(null);const [deleteError,setDeleteError]=useState("");
  const unitsLoaded=useRef(false);const typesLoadedFor=useRef("");
  const [replaced,setReplaced]=useState<ReplacedTopic|null>(null);const [replacedError,setReplacedError]=useState("");
  const [link,setLink]=useState<{state:"idle"|"linked"|"failed";message?:string}>({state:"idle"});
  const [confirmSubmission,setConfirmSubmission]=useState(false);
  const fileControls=useRef<Record<string,HTMLInputElement|null>>({});
  function pickFiles(list:FileList|null,index?:number){
    if(!list)return;const picked=Array.from(list);
    if(files.length+picked.length>30||picked.some(file=>file.size<1||file.size>25*1024*1024||!(/\.(pdf|png|jpe?g|docx)$/i.test(file.name)))){setError("اختر ملفات PDF أو PNG أو JPEG أو DOCX لا تتجاوز 25 ميجابايت؛ الحد الأقصى 30 ملفًا.");return;}
    setError("");setFiles(old=>[...old,...picked.map(file=>({file,id:crypto.randomUUID(),evidenceIndex:index,displayName:""}))]);
  }
  function resetPrepared(){setFiles([]);setResume(false);setEvidence([]);}
  useEffect(() => {
    // Opening a draft sets the council and the classification together, so each list is read whenever it is still missing.
    const controller = new AbortController();const base="/api/admin/typed-topics?";const {signal}=controller;
    const reads:Promise<void>[]=[];
    if(!unitsLoaded.current)reads.push(read<{ governance_units?: { id: string; name_ar: string }[] }>(base, signal).then(value=>{if(signal.aborted)return;unitsLoaded.current=true;setUnits(value.governance_units??[]);}));
    if(unit&&typesLoadedFor.current!==unit)reads.push(read<Choice[]>(`${base}${new URLSearchParams({unitId:unit})}`,signal).then(value=>{if(signal.aborted)return;typesLoadedFor.current=unit;setTypes(value);}));
    if(unit&&version)reads.push(read<Preview>(`${base}${new URLSearchParams({unitId:unit,versionId:version})}`,signal).then(value=>{if(!signal.aborted)setPreview(value);}));
    Promise.all(reads)
      .catch(reason => { if (!signal.aborted) setError(reason instanceof Error ? reason.message : "تعذر تحميل الخيارات."); })
      .finally(() => { if (!signal.aborted) setLoading(false); });
    return () => controller.abort();
  }, [unit, version, attempt]);
  useEffect(()=>{
    window.localStorage.removeItem(LEGACY_DRAFT_KEY);const controller=new AbortController();
    read<DraftSummary[]>("/api/admin/typed-topics?drafts=1",controller.signal)
      .then(value=>{if(controller.signal.aborted)return;setDrafts(Array.isArray(value)?value:[]);setDraftsError("");})
      .catch(reason=>{if(!controller.signal.aborted)setDraftsError(reason instanceof Error?reason.message:"تعذر تحميل مسوداتك.");});
    return()=>controller.abort();
  },[draftsAttempt]);
  function applyDraft(draft:Draft){
    const input={...draft.input,evidence:draft.input.evidence??[]};
    receipt.current={id:draft.request_id,input:inputText(input)};setDraftId(draft.request_id);setSavedInput(inputText(input));
    setUnit(input.unitId);setVersion(input.versionId);setTitle(input.title);setDescription(input.description);setEvidence(input.evidence);setResume(input.evidence.length>0);
    setFiles([]);setSavedFiles(draft.files??[]);setCreated(null);setLink({state:"idle"});setPreview(null);setLoading(true);setAttempt(value=>value+1);
    setDraftNotice("فُتحت مسودتك المحفوظة ويمكنك متابعة تعديلها.");rememberDraft(draft.request_id);
  }
  function startNew(){
    receipt.current=null;setDraftId(null);setSavedInput(null);setUnit("");setVersion("");setTypes([]);typesLoadedFor.current="";setPreview(null);setTitle("");setDescription("");
    resetPrepared();setSavedFiles([]);setCreated(null);setLink({state:"idle"});setError("");setDraftNotice("");setLoading(true);setAttempt(value=>value+1);rememberDraft(null);
  }
  async function openDraft(id:string){
    if(busy.current)return;busy.current=true;setPending(true);setError("");setDraftNotice("");
    try{
      const draft=await fetchDraft(id);
      if(draft?.status==="draft")applyDraft(draft);
      else{setError(draft?"قُدِّم هذا الموضوع من قبل؛ تجده في قائمة موضوعاتك.":"هذه المسودة غير موجودة؛ ربما حُذفت.");setDraftsAttempt(value=>value+1);}
    }catch(reason){setError(reason instanceof Error?reason.message:"تعذر فتح المسودة.");}
    finally{busy.current=false;setPending(false);}
  }
  useEffect(()=>{
    if(!initialDraftId)return;const controller=new AbortController();
    fetchDraft(initialDraftId,controller.signal)
      .then(draft=>{if(controller.signal.aborted)return;if(draft?.status==="draft")applyDraft(draft);else{rememberDraft(null);setError(draft?"قُدِّم هذا الموضوع من قبل؛ تجده في قائمة موضوعاتك.":"هذه المسودة غير موجودة؛ ربما حُذفت.");}})
      .catch(reason=>{if(!controller.signal.aborted)setError(reason instanceof Error?reason.message:"تعذر فتح المسودة.");});
    return()=>controller.abort();
  },[initialDraftId]);
  async function removeDraft(draft:DraftSummary){
    if(busy.current)return;busy.current=true;setPending(true);setDeleteError("");
    try{
      const response=await fetch(`/api/admin/typed-topics?draftId=${draft.request_id}`,{method:"DELETE"});const value=await response.json().catch(()=>null);
      if(!response.ok)throw new Error(value?.error?.message??"تعذر حذف المسودة.");
      setDrafts(old=>old.filter(item=>item.request_id!==draft.request_id));setDeleting(null);if(draft.request_id===draftId)startNew();
    }catch(reason){setDeleteError(reason instanceof Error&&!(reason instanceof TypeError)?reason.message:"انقطع الاتصال. أعد المحاولة.");}
    finally{busy.current=false;setPending(false);}
  }
  useEffect(()=>{
    if(!replacesTopicId)return;let alive=true;
    topicRpc<ReplacedTopic>("get_topic_origin_return_v2",{p_topic_id:replacesTopicId})
      .then(view=>{if(!alive)return;setReplaced(view);
        if(view?.can_resubmit&&view.prefill&&!initialDraftId){setTitle(view.prefill.title??"");setDescription(view.prefill.description??"");if(view.prefill.unit_id){setUnit(view.prefill.unit_id);if(view.prefill.topic_type_version_id)setVersion(view.prefill.topic_type_version_id);}}})
      .catch(reason=>{if(alive)setReplacedError(reason instanceof Error?reason.message:"تعذر تحميل الموضوع المُعاد.");});
    return()=>{alive=false;};
  },[replacesTopicId,initialDraftId]);
  async function finish(result:{topic_id:string;topic_no:string}){
    setCreated(result);setUncertain(false);setDraftId(null);setDraftsAttempt(value=>value+1);rememberDraft(null);
    if(!replacesTopicId||!replaced?.can_resubmit)return;
    try{await topicRpc("link_replacement_topic_v2",{p_returned_topic_id:replacesTopicId,p_new_topic_id:result.topic_id});setLink({state:"linked"});}
    catch(reason){setLink({state:"failed",message:reason instanceof Error?reason.message:"تعذر ربط الموضوع الجديد بالموضوع المُعاد."});}
  }
  const inputJson=()=>inputText({title,description,unitId:unit,versionId:version,evidence:resume?evidence:[]});
  async function command(body:unknown){const response=await fetch("/api/admin/typed-topics",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(body)});const value=await response.json().catch(()=>null);if(!response.ok||!value?.data){throw new SubmissionFailure(`${value?.error?.message??"تعذر إتمام العملية."}${value?.error?.traceId?` رقم التتبع: ${value.error.traceId}`:""}`,response.status>=400&&response.status<500&&Boolean(value?.error));}return value.data;}
  async function uploadPending(input:string,id:string){
    for(const [index,picked] of files.entries()){
      if(savedFiles.some(saved=>saved.id===picked.id))continue;
      setProgress(`جارٍ رفع المرفق ${index+1} من ${files.length}…`);const form=new FormData();form.set("file",picked.file);form.set("submissionId",id);form.set("fileId",picked.id);form.set("input",input);if(picked.displayName.trim())form.set("displayName",picked.displayName.trim());if(picked.evidenceIndex!==undefined)form.set("evidenceIndex",String(picked.evidenceIndex));
      const uploaded=await fetch("/api/admin/typed-topics/files",{method:"POST",body:form});const value=await uploaded.json().catch(()=>null);
      if(!uploaded.ok||value?.data?.id!==picked.id)throw new SubmissionFailure(`${value?.error?.message??"تعذر تأكيد رفع المرفق؛ لم يُقدم الموضوع."}${value?.error?.traceId?` رقم التتبع: ${value.error.traceId}`:""}`,uploaded.status>=400&&uploaded.status<500&&Boolean(value?.error));
      // Stored for good: a failure of the next file must not send this one again or hide it from the draft.
      setSavedFiles(old=>[...old.filter(item=>item.id!==picked.id),{id:picked.id,file_name:picked.file.name,display_name:picked.displayName.trim()||null,file_size_bytes:picked.file.size,evidence_index:picked.evidenceIndex??null}]);
      setFiles(old=>old.filter(item=>item.id!==picked.id));
    }
  }
  /** The draft exists on the server from here on, whatever happens to its files. */
  function draftSaved(input:string){const id=receipt.current?.id;if(!id)return;setDraftId(id);setSavedInput(input);rememberDraft(id);setDraftsAttempt(value=>value+1);}
  async function saveDraft(){
    if(busy.current||!canSave)return false;
    busy.current=true;setPending(true);setError("");setDraftNotice("");const input=inputJson();
    if(!receipt.current)receipt.current={input,id:crypto.randomUUID()};else receipt.current.input=input;
    let stored=false;
    try{
      setProgress("جارٍ حفظ المسودة…");await command({...JSON.parse(input),requestId:receipt.current.id,action:"save_draft"});stored=true;draftSaved(input);
      await uploadPending(input,receipt.current.id);setDraftsAttempt(value=>value+1);setDraftNotice("حُفظت المسودة ويمكنك العودة إليها لاحقًا.");return true;
    }catch(reason){const text=reason instanceof Error&&!(reason instanceof TypeError)?reason.message:"انقطع الاتصال.";setError(stored?`حُفظت المسودة، لكن لم يكتمل رفع المرفقات. ${text}`:text);return false;}
    finally{busy.current=false;setPending(false);setProgress("");}
  }
  async function removeSavedFile(file:SavedFile){
    if(!receipt.current||pending)return;setPending(true);setError("");
    try{const response=await fetch(`/api/admin/typed-topics/files?submissionId=${receipt.current.id}&fileId=${file.id}`,{method:"DELETE"});const value=await response.json().catch(()=>null);if(!response.ok)throw new Error(value?.error?.message??"تعذر حذف المرفق.");setSavedFiles(old=>old.filter(item=>item.id!==file.id));setDraftNotice("حُذف المرفق من المسودة.");}
    catch(reason){setError(reason instanceof Error?reason.message:"تعذر حذف المرفق.");}finally{setPending(false);}
  }
  async function submit() {
    if (busy.current || !preview || loading || title.trim().length < 5 || description.trim().length < 10 || !requirementsReady) return;
    busy.current = true; setPending(true); setError(""); setDraftNotice("");
    const input = inputJson();
    if (!receipt.current) receipt.current = { input, id: crypto.randomUUID() }; else receipt.current.input=input;
    try {
      // After a lost answer the topic may already exist: ask before sending anything again.
      if(uncertain){setProgress("جارٍ التحقق من التقديم السابق…");const known=await fetchDraft(receipt.current.id);if(known?.status==="submitted"&&known.result?.topic_id){await finish(known.result);return;}}
      setProgress("جارٍ تجهيز الطلب دون تقديمه…");
      const prepared=await command({...JSON.parse(input),requestId:receipt.current.id,action:"save_draft"});
      if(!prepared.request_id)throw new Error("تعذر التحقق من تجهيز الطلب؛ أعد التحقق قبل المحاولة بطلب آخر.");
      if(prepared.result?.topic_id&&prepared.result?.topic_no){await finish(prepared.result);return;}
      draftSaved(input);await uploadPending(input,receipt.current.id);
      setProgress("اكتملت المرفقات؛ جارٍ التحقق والتقديم…");
      const response = await fetch("/api/admin/typed-topics", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ action:"submit",requestId: receipt.current.id }) });
      const payload = await response.json().catch(()=>null);
      if(response.status>=500 || !payload || (response.ok && (!payload.data?.topic_id || !payload.data?.topic_no)))setUncertain(true);
      if (!response.ok) throw new SubmissionFailure(`${payload?.error?.message ?? "تعذر تقديم الموضوع."}${payload?.error?.traceId ? ` رقم التتبع: ${payload.error.traceId}` : ""}`,response.status>=400&&response.status<500&&Boolean(payload?.error));
      if (!payload?.data?.topic_id || !payload.data.topic_no) throw new Error("تعذر التحقق من نتيجة التقديم؛ راجع قائمة موضوعاتك."); await finish(payload.data);
    } catch (reason) { const confirmed=reason instanceof SubmissionFailure&&reason.confirmed;setUncertain(!confirmed);/* A refusal keeps the same draft and files: a new identity here left a duplicate draft behind every attempt. */setError(reason instanceof Error && !(reason instanceof TypeError) ? reason.message : "انقطع الاتصال. تحقق من التقديم قبل إنشاء طلب جديد."); }
    finally { busy.current = false; setPending(false);setProgress(""); }
  }
  const locked=pending||uncertain;
  const canSave=Boolean(preview)&&!loading&&title.trim().length>=5&&description.trim().length>=10;
  const unsaved=!created&&(files.length>0||(savedInput!==null?savedInput!==inputJson():description.trim().length>0));
  function leave(next:Leaving){if(next.kind==="new")startNew();else void openDraft(next.id);}
  function requestLeave(next:Leaving){if(unsaved)setLeaving(next);else leave(next);}
  const otherDrafts=drafts.filter(draft=>draft.request_id!==draftId);
  const required=preview?.authoring?.required_attachment_count??0;
  const totalFiles=files.length+savedFiles.length;
  const requirementsReady=totalFiles>=required&&(!resume||(evidence.length>0&&evidence.every((item,index)=>item.meeting_date&&item.decision_text.trim().length>=3&&item.bypass_reason.trim().length>=10&&(files.some(f=>f.evidenceIndex===index)||savedFiles.some(f=>f.evidence_index===index)))));
  function filePicker(index?:number){const key=index===undefined?"main":`proof-${index}`;return <div className="mt-4 space-y-3 rounded-q-control border border-q-border bg-q-surface-2 p-4"><label htmlFor={`files-${key}`} className="block text-q-ui font-bold">{index===undefined?"مرفقات الموضوع":"محضر أو دليل المرحلة"}</label><input id={`files-${key}`} ref={el=>{fileControls.current[key]=el;}} type="file" multiple accept=".pdf,.png,.jpg,.jpeg,.docx" disabled={locked} className="sr-only" onChange={event=>{pickFiles(event.target.files,index);event.target.value="";}}/><Button variant="secondary" disabled={locked} onClick={()=>fileControls.current[key]?.click()}>اختيار الملفات</Button><p className="text-q-caption text-q-text-2">PDF أو PNG أو JPEG أو DOCX؛ 25 ميجابايت لكل ملف. ويمكن تسمية كل مرفق باسم أوضح اختياريًا.</p><ul className="space-y-2">{savedFiles.filter(f=>(f.evidence_index??undefined)===index).map(f=><li key={f.id} className="flex min-w-0 flex-wrap items-center justify-between gap-3 rounded-q-control border border-q-success bg-q-success-soft p-3"><span className="min-w-0 break-all text-q-ui">{f.display_name||f.file_name} <span className="text-q-caption text-q-text-2">(محفوظ)</span></span><Button variant="secondary" disabled={locked} onClick={()=>void removeSavedFile(f)} aria-label={`حذف ${f.display_name||f.file_name} من المسودة`}>حذف</Button></li>)}{files.filter(f=>f.evidenceIndex===index).map(f=><li key={f.id} className="grid min-w-0 gap-3 rounded-q-control border border-q-border p-3 sm:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_auto] sm:items-end"><span className="min-w-0 break-all text-q-ui">{f.file.name}</span><label className="text-q-caption font-bold text-q-text-2">{`اسم المرفق ${f.file.name} (اختياري)`}<input aria-label={`اسم المرفق ${f.file.name} (اختياري)`} className={field} maxLength={200} disabled={locked} value={f.displayName} onChange={event=>setFiles(old=>old.map(item=>item.id===f.id?{...item,displayName:event.target.value}:item))} placeholder="مثال: محضر اعتماد الخطة"/></label><Button variant="secondary" disabled={locked} onClick={()=>setFiles(old=>old.filter(item=>item.id!==f.id))} aria-label={`إزالة ${f.file.name}`}>إزالة</Button></li>)}</ul></div>;}
  return <section className="space-y-6 text-q-text" dir="rtl">
    {!created&&(draftId||drafts.length>0||draftsError)&&<Card className="p-6 sm:p-8">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div><h2 className="text-q-h3 font-bold">مسوداتي</h2><p className="mt-1 text-q-ui text-q-text-2">{draftId?"تعمل الآن على مسودة محفوظة.":"أكمل مسودة سابقة، أو ابدأ موضوعًا جديدًا في النموذج أدناه."}</p></div>
        {draftId&&<Button variant="secondary" disabled={locked} onClick={()=>requestLeave({kind:"new"})}>موضوع جديد</Button>}
      </div>
      {draftsError&&<div className="mt-4 flex flex-wrap items-center gap-3"><InlineMessage tone="error">{draftsError}</InlineMessage><Button variant="secondary" onClick={()=>setDraftsAttempt(value=>value+1)}>إعادة المحاولة</Button></div>}
      {otherDrafts.length>0&&<ul aria-label="المسودات المحفوظة" className="mt-4 max-h-96 space-y-3 overflow-y-auto">{otherDrafts.map(draft=><li key={draft.request_id} className="flex min-w-0 flex-wrap items-center justify-between gap-3 rounded-q-control border border-q-border bg-q-surface-2 p-3">
        <div className="min-w-0 flex-1 basis-60"><p className="break-words text-q-ui font-bold">{draft.title||"مسودة بلا عنوان"}</p><p className="mt-1 text-q-caption text-q-text-2">{[draft.unit_name_ar,draft.file_count?`المرفقات: ${draft.file_count}`:"بلا مرفقات",`آخر حفظ: ${draftTime.format(new Date(draft.updated_at))}`].filter(Boolean).join(" · ")}</p></div>
        <div className="flex flex-wrap gap-2"><Button variant="secondary" disabled={locked} onClick={()=>requestLeave({kind:"open",id:draft.request_id})} aria-label={`متابعة المسودة ${draft.title??""}`}>متابعة</Button><Button variant="ghost" disabled={locked} onClick={()=>{setDeleteError("");setDeleting(draft);}} aria-label={`حذف المسودة ${draft.title??""}`}>حذف</Button></div>
      </li>)}</ul>}
    </Card>}
    {created ? <Card className="p-6 sm:p-8">
      <InlineMessage tone="success">تم تقديم الموضوع</InlineMessage>
      <h2 className="mt-6 text-q-h2 font-bold">تم تقديم الموضوع</h2><p className="mt-2 text-q-body font-bold">{title}</p><p className="mt-2 text-q-ui text-q-text-2">{created.topic_no}</p>
      <p className="mt-4 text-q-ui text-q-text-2">{resume?"أُرسلت محاضر المراحل السابقة للمراجعة المستقلة؛ لن يتجاوز المسار هذه المراحل قبل اعتماد الأدلة.":"رُبطت المرفقات بالموضوع وبدأ مساره من أول مرحلة."}</p>
      {link.state==="linked"&&<InlineMessage tone="success" className="mt-4">رُبط بالموضوع المُعاد، ويظهر في كليهما أنه بديل عنه.</InlineMessage>}
      {link.state==="failed"&&<InlineMessage tone="error" className="mt-4">قُدِّم الموضوع، لكن تعذر ربطه بالموضوع المُعاد: {link.message}</InlineMessage>}
      <Link className="mt-6 inline-flex min-h-11 items-center text-q-ui font-bold text-q-link" href={`/admin/topics/${created.topic_id}`}>عرض الموضوع ومرفقاته</Link>
      {!replacesTopicId&&<Button variant="secondary" className="ms-4 mt-6" onClick={startNew}>إنشاء موضوع آخر</Button>}
    </Card> : <form onSubmit={event => { event.preventDefault(); if(requirementsReady)setConfirmSubmission(true); }} className="space-y-6">
      {replacesTopicId&&replaced?.can_resubmit&&<InlineMessage tone="info">تقدّمه بديلاً عن موضوع أعاده {replaced.returned_from_unit_name_ar??"المجلس"}{replaced.reason?` للسبب: ${replaced.reason}`:""}. عُبّئت بياناته؛ عدّل ما يلزم قبل التقديم، وسيُربط به.</InlineMessage>}
      {replacesTopicId&&replaced&&!replaced.can_resubmit&&<InlineMessage tone="warning">{replaced.replaced_by_topic_no?`قُدِّم بديل لهذا الموضوع من قبل (${replaced.replaced_by_topic_no})؛ ما تقدّمه هنا لن يُربط به.`:"لا يمكنك تقديم بديل لهذا الموضوع؛ ما تقدّمه هنا موضوع مستقل."}</InlineMessage>}
      {replacedError&&<InlineMessage tone="error">{replacedError}</InlineMessage>}
      <Card className="p-6 sm:p-8">
        <h2 className="text-q-h3 font-bold">جهة التقديم</h2>
        <p className="mt-2 text-q-ui text-q-text-2">المجالس الظاهرة ضمن نطاق تقديمك. اختر المجلس لتظهر تصنيفاته المتاحة.</p>
        <fieldset disabled={locked} className="mt-6 grid min-w-0 gap-4 sm:grid-cols-2">
          <label className="text-q-ui font-bold">المجلس<select aria-label="المجلس" className={field} value={unit} disabled={locked||loading||savedFiles.length>0} onChange={event => { resetPrepared();setLoading(true);setError("");setUnit(event.target.value);setVersion("");setTypes([]);setPreview(null); }}><option value="">اختر المجلس</option>{units.map(value => <option key={value.id} value={value.id}>{value.name_ar}</option>)}</select></label>
          <label className="text-q-ui font-bold">تصنيف الموضوع<select aria-label="تصنيف الموضوع" className={field} value={version} disabled={!unit||loading||locked||savedFiles.length>0} onChange={event => { resetPrepared();setLoading(true);setError("");setVersion(event.target.value);setPreview(null);setTitle(types.find(value=>value.topic_type_version_id===event.target.value)?.topic_type_name_ar??""); }}><option value="">اختر التصنيف</option>{types.map(value=><option key={value.topic_type_version_id} value={value.topic_type_version_id}>{value.topic_type_name_ar}</option>)}</select></label>
        </fieldset>
        {savedFiles.length>0&&<p className="mt-3 text-q-caption text-q-text-2">المجلس والتصنيف مقفلان لأن في هذه المسودة مرفقات محفوظة. احذف مرفقاتها لتغييرهما، أو اضغط «موضوع جديد» لبدء موضوع آخر مع بقاء هذه المسودة.</p>}
        {loading&&<p className="mt-4 text-q-ui text-q-text-2" role="status">جارٍ التحقق من الخيارات والمسار…</p>}
        {!loading&&!unit&&!error&&!units.length&&<InlineMessage tone="info" className="mt-4">لا توجد مجالس نشطة متاحة للتقديم. تحقق من تفعيل المجلس واكتمال متطلباته، أو اطلب من مسؤول النظام مراجعة نطاق تقديمك.</InlineMessage>}
        {unit&&!version&&!loading&&!error&&!types.length&&<InlineMessage tone="info" className="mt-4">لا توجد تصنيفات منشورة ومتاحة لهذا المجلس.</InlineMessage>}
        {!unit&&!loading&&units.length>0&&<p className="mt-3 text-q-caption text-q-text-3">اختيار التصنيف يتاح بعد تحديد المجلس.</p>}
      </Card>
      {preview&&<Card className="p-6 sm:p-8">
        <h2 className="text-q-h3 font-bold">مسار الموضوع</h2>
        <ol className="mt-4 flex flex-wrap gap-3">{preview.steps.map((step,index)=><li key={index} className="flex items-center gap-3 rounded-q-control border border-q-border bg-q-surface-2 px-4 py-3 text-q-ui"><span className="font-bold text-q-primary">{index+1}</span>{step.name_ar}</li>)}</ol>
        <p className="mt-4 text-q-ui text-q-text-2">{required?`المرفقات المطلوبة: ${required} على الأقل، تُرفع قبل تقديم الموضوع.`:"لا يتطلب التصنيف مرفقات إلزامية."}</p>
        {preview.authoring?.submission_instructions?.trim()&&<section aria-label="تعليمات التقديم" className="mt-6 border-t border-q-border pt-6"><details open key={version}><summary className="min-h-11 cursor-pointer text-q-h3 font-bold">تعليمات التقديم</summary><div className="mt-4"><InstructionContent value={preview.authoring.submission_instructions}/></div></details></section>}
      </Card>}
      {preview&&<Card className="p-6 sm:p-8"><h2 className="text-q-h3 font-bold">نوع التقديم</h2><fieldset disabled={locked} className="mt-4 flex flex-wrap gap-4 text-q-ui"><label className="flex min-h-11 items-center gap-2"><input type="radio" name="submissionMode" checked={!resume} onChange={()=>{setResume(false);setEvidence([]);setFiles(old=>old.filter(f=>f.evidenceIndex===undefined));}}/>موضوع جديد</label><label className="flex min-h-11 items-center gap-2"><input type="radio" name="submissionMode" checked={resume} disabled={!preview.can_resume||(preview.prior_steps?.length??0)<2} onChange={()=>setResume(true)}/>استكمال مسار سابق</label></fieldset>{(!preview.can_resume||(preview.prior_steps?.length??0)<2)&&<p className="mt-2 text-q-caption text-q-text-2">{!preview.can_resume?"استكمال المسار يتطلب صلاحية توثيق المراحل السابقة.":"هذا المسار لا يحتوي على مراحل سابقة مع مرحلة متبقية."}</p>}{resume&&<div className="mt-4 space-y-4"><InlineMessage tone="info">أثبت المراحل المنفذة قبل دخول النظام بالترتيب. لا تُفعّل المرحلة التالية إلا بعد مراجعة مستقلة للمحاضر.</InlineMessage><label className="block text-q-ui font-bold">عدد المراحل المنفذة<select className={field} disabled={locked} value={evidence.length} onChange={event=>{const count=Number(event.target.value);setEvidence((preview.prior_steps??[]).slice(0,count).map((s,i)=>evidence[i]??{template_step_id:s.template_step_id,meeting_date:"",meeting_reference:"",decision_type:"approved",decision_text:"",bypass_reason:""}));setFiles(old=>old.filter(f=>f.evidenceIndex===undefined||f.evidenceIndex<count));}}><option value={0}>اختر المراحل السابقة</option>{preview.prior_steps?.slice(0,-1).map((s,i)=><option key={s.template_step_id} value={i+1}>{i+1} — حتى {s.name_ar}</option>)}</select></label>{evidence.map((item,index)=><fieldset disabled={locked} key={item.template_step_id} className="rounded-q-card border border-q-border p-4"><legend className="px-2 text-q-ui font-bold">{preview.prior_steps?.[index]?.name_ar}</legend><div className="grid gap-4 sm:grid-cols-2">{([{key:"meeting_date",label:"تاريخ الاجتماع",type:"date"},{key:"meeting_reference",label:"رقم المحضر (اختياري)",type:"text"},{key:"decision_text",label:"نص القرار",type:"text"},{key:"bypass_reason",label:"سبب استكمال المسار خارج النظام",type:"text"}] as const).map(f=><label key={f.key} className="text-q-ui font-bold">{f.label}<input type={f.type} maxLength={f.key==="meeting_reference"?200:f.key==="decision_text"?4000:f.key==="bypass_reason"?2000:undefined} max={f.type==="date"?new Date().toISOString().slice(0,10):undefined} className={field} value={item[f.key]} onChange={event=>setEvidence(old=>old.map((e,i)=>i===index?{...e,[f.key]:event.target.value}:e))}/></label>)}</div><label className="mt-4 block text-q-ui font-bold">نتيجة المرحلة السابقة<select className={field} value={item.decision_type} onChange={event=>setEvidence(old=>old.map((e,i)=>i===index?{...e,decision_type:event.target.value}:e))}><option value="approved">موافقة / اعتماد</option><option value="recommended">توصية</option><option value="referred">إحالة للمجلس التالي</option><option value="completed">إتمام المرحلة</option></select></label>{filePicker(index)}</fieldset>)}</div>}</Card>}
      <Card className="p-6 sm:p-8">
        <h2 className="text-q-h3 font-bold">بيانات الموضوع</h2>
        <fieldset disabled={locked} className="mt-6 min-w-0 space-y-4">
          <label className="block text-q-ui font-bold">عنوان الموضوع<input className={field} value={title} minLength={5} maxLength={300} onChange={event=>setTitle(event.target.value)} placeholder="اكتب عنوانًا واضحًا للموضوع"/></label>
          <label className="block text-q-ui font-bold">تفاصيل الموضوع<textarea className={field} value={description} minLength={10} maxLength={10000} rows={6} onChange={event=>setDescription(event.target.value)} placeholder="وضّح الطلب والمعلومات التي يحتاجها المجلس"/></label>
        </fieldset>
        {preview&&filePicker()}
        {preview&&!requirementsReady&&<InlineMessage tone="info" className="mt-4">أكمل المرفقات المطلوبة{resume?" وتاريخ وقرار وسبب ومحضر كل مرحلة سابقة":""} قبل التقديم. الملفات تُرفع وتُفحص قبل إرسال الطلب.</InlineMessage>}
        {progress&&<p role="status" className="mt-4 text-q-ui text-q-text-2">{progress}</p>}
        {draftNotice&&<InlineMessage tone="success" className="mt-4">{draftNotice}</InlineMessage>}
        {error&&<div className="mt-4 space-y-3"><InlineMessage tone="error">{error}</InlineMessage>{!uncertain&&<Button variant="secondary" disabled={pending} onClick={()=>{setLoading(true);setError("");setPreview(null);setAttempt(value=>value+1);}}>تحديث الخيارات</Button>}</div>}
        {uncertain&&<div className="mt-4 space-y-3"><p className="text-q-ui text-q-text-2">المدخلات مقفلة لحماية الطلب من التكرار. التحقق يعيد الطلب نفسه بأمان.</p><Button variant="secondary" pending={pending} onClick={()=>void submit()}>التحقق من التقديم</Button><Link href="/admin/topics" className="ms-4 inline-flex min-h-11 items-center text-q-ui text-q-link">مراجعة قائمة الموضوعات</Link></div>}
        <footer className="mt-6 flex flex-wrap items-center gap-4 border-t border-q-border pt-6"><Button type="submit" pending={pending} pendingLabel="جارٍ تجهيز وتقديم الموضوع…" disabled={uncertain||loading||!preview||!requirementsReady||title.trim().length<5||description.trim().length<10}>تقديم الموضوع</Button><Button variant="secondary" pending={pending} pendingLabel="جارٍ حفظ المسودة…" disabled={uncertain||!canSave} onClick={()=>void saveDraft()}>حفظ كمسودة</Button><Link href="/admin/topics" className="inline-flex min-h-11 items-center text-q-ui text-q-link">العودة للموضوعات</Link></footer>
        {!preview&&!error&&<p className="mt-3 text-q-caption text-q-text-2">اختر المجلس والتصنيف للتحقق من جاهزية المسار أولًا.</p>}
        {preview&&(title.trim().length<5||description.trim().length<10)&&<p className="mt-3 text-q-caption text-q-text-2">للتقديم: أدخل عنوانًا من 5 أحرف على الأقل وتفاصيل من 10 أحرف على الأقل.</p>}
      </Card>
    </form>}
    {leaving&&<Dialog title="تغييرات لم تُحفظ" description="في النموذج كتابة أو مرفقات لم تُحفظ بعد، وتضيع إذا تابعت دون حفظ." closeDisabled={pending} onClose={()=>setLeaving(null)}
      footer={<><Button variant="secondary" disabled={pending} onClick={()=>setLeaving(null)}>البقاء هنا</Button><Button variant="secondary" disabled={pending} onClick={()=>{const next=leaving;setLeaving(null);leave(next);}}>المتابعة دون حفظ</Button><Button pending={pending} pendingLabel="جارٍ حفظ المسودة…" disabled={!canSave} onClick={()=>{const next=leaving;void saveDraft().then(saved=>{setLeaving(null);if(saved)leave(next);});}}>حفظ المسودة والمتابعة</Button></>}>
      {!canSave&&<InlineMessage tone="info">لحفظ المسودة اختر المجلس والتصنيف، واكتب عنوانًا من 5 أحرف وتفاصيل من 10 أحرف على الأقل.</InlineMessage>}
    </Dialog>}
    {deleting&&<Dialog title="حذف المسودة" description="تُحذف المسودة ومرفقاتها نهائيًا ولا يمكن استعادتها." closeDisabled={pending} onClose={()=>setDeleting(null)}
      footer={<><Button variant="secondary" disabled={pending} onClick={()=>setDeleting(null)}>إلغاء</Button><Button variant="danger" pending={pending} pendingLabel="جارٍ الحذف…" onClick={()=>void removeDraft(deleting)}>حذف المسودة</Button></>}>
      <p className="break-words text-q-ui font-bold">{deleting.title||"مسودة بلا عنوان"}</p>
      {deleteError&&<InlineMessage tone="error">{deleteError}</InlineMessage>}
    </Dialog>}
    {confirmSubmission&&<Dialog
      title="تأكيد تقديم الموضوع"
      description="بعد التقديم يبدأ المسار الرسمي ولا يمكنك تعديل بيانات الموضوع أو مرفقاته من نموذج التقديم."
      closeDisabled={pending}
      onClose={()=>setConfirmSubmission(false)}
      footer={<><Button variant="secondary" disabled={pending} onClick={()=>setConfirmSubmission(false)}>العودة للتعديل</Button><Button pending={pending} pendingLabel="جارٍ تقديم الموضوع…" onClick={()=>{setConfirmSubmission(false);void submit();}}>تأكيد تقديم الموضوع</Button></>}
    >
      <InlineMessage tone="info">راجع العنوان والتفاصيل والمرفقات. اختر «العودة للتعديل» إذا كان الموضوع يحتاج أي تغيير.</InlineMessage>
      <div className="rounded-q-control border border-q-border bg-q-surface-2 p-4">
        <p className="text-q-ui font-bold">{title.trim()}</p>
        <p className="mt-2 text-q-caption text-q-text-2">{totalFiles} مرفق · {preview?.steps.length??0} مرحلة في المسار</p>
      </div>
    </Dialog>}
  </section>;
}
