"use client";
import {useState} from "react";
import {ArrowDown,ArrowUp,ClipboardList,FileSearch,ListPlus,Paperclip,Trash2} from "lucide-react";
import Link from "next/link";
import {Button} from "@/shared/ui/button";
import {Badge} from "@/shared/ui/badge";
import {InstructionContent} from "@/shared/content/instruction-content";
import type {AgendaItem,MeetingTopicAttachment} from "../model/meeting";
import {TopicAttachmentsPanel} from "./topic-attachments-panel";
import {TopicContextDialog} from "./stage/topic-context-dialog";
import {groupAgendaByDomain,type AgendaStructure} from "../model/agenda-structure";
import {OpeningItemsList} from "./opening-items-list";
import {InlineMessage} from "@/shared/ui/inline-message";

type DownloadState={pendingItemId:string|null;errorItemId:string|null;error:string|null;onChange:(agendaItemId:string,allowed:boolean,revision:number)=>void};
type Props={meetingId:string;items:AgendaItem[];attachments:MeetingTopicAttachment[];editable:boolean;busy:boolean;eligibleCount:number|null;canAddDirect?:boolean;onAddProposals:()=>void;onAddDirect?:()=>void;onMove:(index:number,direction:-1|1)=>void;onRemove:(id:string)=>void;onEditInstructions?:(item:AgendaItem)=>void;/** A direct topic has no administrative file page; its files are attached from the agenda. */onAttachToDirectTopic?:(topicId:string,file:File)=>Promise<void>;downloadState?:DownloadState;structure?:AgendaStructure|null};

function AgendaItemAttachments({meetingId,item,attachments,downloadState}:{meetingId:string;item:AgendaItem;attachments:MeetingTopicAttachment[];downloadState?:DownloadState}){
 const topicId=item.topic?.id;
 if(!topicId)return null;
 const itemFiles=attachments.filter((attachment)=>attachment.topic_id===topicId);
 const downloads=downloadState&&itemFiles.length>0?{
  allowed:itemFiles.every((file)=>file.download_allowed===true),
  canChange:itemFiles.some((file)=>file.viewer_can_manage_downloads===true),
  pending:downloadState.pendingItemId===item.id,
  error:downloadState.errorItemId===item.id?downloadState.error:null,
  onChange:(allowed:boolean)=>downloadState.onChange(item.id,allowed,itemFiles[0]?.download_revision??0),
 }:undefined;
 return <TopicAttachmentsPanel meetingId={meetingId} attachments={itemFiles} compact downloads={downloads}/>;
}

/** Attaches files to a direct topic, one at a time, with pending, success and failure beside the button. */
function DirectTopicAttach({topicId,title,busy,onAttach}:{topicId:string;title:string;busy:boolean;onAttach:(topicId:string,file:File)=>Promise<void>}){
 const [pending,setPending]=useState(false);
 const [result,setResult]=useState<{tone:"success"|"error";text:string}|null>(null);
 async function attach(files:FileList|null){
  const list=[...(files??[])];if(!list.length||pending)return;
  setPending(true);setResult(null);
  const failed:string[]=[];
  for(const file of list){try{await onAttach(topicId,file);}catch(error){failed.push(`تعذر رفع «${file.name}»: ${error instanceof Error?error.message:"أعد المحاولة"}`);}}
  setPending(false);
  setResult(failed.length?{tone:"error",text:failed.join("؛ ")}:{tone:"success",text:list.length===1?`أُرفق «${list[0].name}».`:`أُرفقت ${list.length} ملفات.`});
 }
 return <div className="space-y-2"><label className={`inline-flex min-h-11 cursor-pointer items-center gap-2 rounded-q-control border border-q-border px-4 text-q-ui font-bold text-q-link ${pending||busy?"pointer-events-none opacity-50":""}`}><Paperclip size={18}/>{pending?"جارٍ الرفع…":"إرفاق ملف"}<input type="file" multiple className="sr-only" aria-label={`إرفاق ملف إلى «${title}»`} disabled={pending||busy} onChange={(event)=>{const files=event.target.files;void attach(files).finally(()=>{event.target.value="";});}}/></label>{result&&<InlineMessage tone={result.tone}>{result.text}</InlineMessage>}</div>;
}

export function MeetingAgendaPanel({meetingId,items,attachments,editable,busy,eligibleCount,canAddDirect,onAddProposals,onAddDirect,onMove,onRemove,onEditInstructions,onAttachToDirectTopic,downloadState,structure}:Props){
 const sections=groupAgendaByDomain(items,structure);const flatIndex=new Map(items.map((entry,position)=>[entry.id,position]));
 const [contextTopic,setContextTopic]=useState<AgendaItem["topic"]|null>(null);
 return <section className="p-4" aria-labelledby="meeting-agenda-title">
  <div className="mb-4 flex flex-wrap items-center justify-between gap-3"><div><h3 id="meeting-agenda-title" className="flex items-center gap-2 text-q-h3 font-bold text-q-text"><ClipboardList size={20}/>جدول الأعمال</h3><p className="mt-2 text-q-caption text-q-text-2">الموضوعات المدرجة في هذا الاجتماع وبترتيب مناقشتها.</p></div><div className="flex flex-wrap items-center gap-2"><Badge tone="info">{items.length} بند</Badge>{editable&&eligibleCount!==null&&<Button variant="secondary" disabled={busy} aria-label={`عرض ${eligibleCount} موضوعات مقترحة`} onClick={onAddProposals}><ListPlus size={18}/>المقترحات <Badge tone="info">{eligibleCount}</Badge></Button>}{editable&&canAddDirect&&onAddDirect&&<Button disabled={busy} onClick={onAddDirect}><ListPlus size={18}/>موضوع مباشر</Button>}</div></div>
  {!items.length&&!structure?.opening_items.length?<div className="rounded-q-card border border-dashed border-q-border bg-q-surface-2 p-8 text-center"><ClipboardList className="mx-auto text-q-text-3" size={28}/><h4 className="mt-3 text-q-h3 font-bold">جدول الأعمال فارغ</h4><p className="mt-2 text-q-ui text-q-text-2">أضف موضوعاً مباشراً، أو اختر موضوعاً مؤهلاً من المقترحات إن وجدت.</p></div>:<div className="space-y-6">{sections.map((section)=><section key={section.key} aria-label={section.title||undefined} className="space-y-3">{section.title&&<h4 className="text-q-h3 font-bold text-q-text">{section.ordinal} {section.title}</h4>}{section.opening.length>0&&<OpeningItemsList items={section.opening}/>}<div className="space-y-4">{section.items.map((item,position)=>{const index=flatIndex.get(item.id)??0;return <article key={item.id} className="rounded-q-card border border-q-border bg-q-surface p-4">
   <div className="flex flex-wrap items-start gap-3"><Badge tone="info">{item.agenda_order}</Badge>{/* A basis, not 0: on a narrow screen the buttons move below instead of squeezing the title. */}<div className="min-w-0 grow basis-60 space-y-3"><div className="flex flex-wrap items-center gap-2"><h4 className="text-q-h3 font-bold text-q-text">{item.topic?.title_ar??"موضوع غير متاح"}</h4>{item.topic?.is_direct&&<Badge tone="neutral">موضوع مباشر</Badge>}<Badge tone={item.requires_voting===false?"neutral":"warning"}>{item.requires_voting===false?"مناقشة فقط":"يتطلب تصويتاً"}</Badge></div><p className="text-q-caption text-q-text-2">{item.topic?.topic_no}{item.topic?.category_name_ar?` · ${item.topic.category_name_ar}`:""}</p>
    {item.topic?.submitted_by_name_ar&&<p className="text-q-ui text-q-text-2">مقدم الموضوع: {item.topic.submitted_by_name_ar}</p>}
    <details className="rounded-q-control border border-q-border p-3"><summary className="min-h-11 cursor-pointer text-q-ui font-bold">تعليمات المناقشة</summary>{item.discussion_instructions?<InstructionContent value={item.discussion_instructions}/>:<p className="text-q-ui text-q-text-2">لا توجد تعليمات مناقشة لهذا الموضوع.</p>}{onEditInstructions&&<Button variant="secondary" disabled={busy} onClick={()=>onEditInstructions(item)}>تعديل تعليمات المناقشة</Button>}</details>
    {item.topic?.id&&<><AgendaItemAttachments meetingId={meetingId} item={item} attachments={attachments} downloadState={downloadState}/>
     <div className="flex flex-wrap gap-2">{item.topic.context&&<Button variant="secondary" onClick={()=>setContextTopic(item.topic)}><FileSearch size={18}/>عرض تفاصيل الموضوع وقراراته السابقة</Button>}{editable&&!item.topic.is_direct&&<Link href={`/admin/topics/${item.topic.id}`} className="inline-flex min-h-11 items-center text-q-ui text-q-link">فتح ملف الموضوع الإداري</Link>}{editable&&item.topic.is_direct&&onAttachToDirectTopic&&<DirectTopicAttach topicId={item.topic.id} title={item.topic.title_ar} busy={busy} onAttach={onAttachToDirectTopic}/>}</div>
    </>}
   </div>{editable&&<div className="flex flex-wrap gap-2"><Button variant="secondary" disabled={busy||position===0} aria-label="نقل البند إلى أعلى" onClick={()=>onMove(index,-1)}><ArrowUp size={18}/></Button><Button variant="secondary" disabled={busy||position===section.items.length-1} aria-label="نقل البند إلى أسفل" onClick={()=>onMove(index,1)}><ArrowDown size={18}/></Button><Button variant="danger" disabled={busy} aria-label="إزالة من جدول الأعمال" onClick={()=>onRemove(item.id)}><Trash2 size={18}/></Button></div>}</div>
  </article>})}</div></section>)}</div>}
  {contextTopic?.context&&<TopicContextDialog title={contextTopic.title_ar} context={contextTopic.context} onClose={()=>setContextTopic(null)}/>}
 </section>;
}
