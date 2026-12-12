import {fireEvent,render,screen} from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import {expect,it,vi} from "vitest";
import {MeetingAgendaPanel} from "./meeting-agenda-panel";
it("keeps proposed topics behind one compact counter action inside the agenda header",()=>{
 const open=vi.fn();
 render(<MeetingAgendaPanel meetingId="meeting" items={[]} attachments={[]} editable busy={false} eligibleCount={3} onAddProposals={open} onMove={()=>{}} onRemove={()=>{}}/>);
 fireEvent.click(screen.getByRole("button",{name:"عرض 3 موضوعات مقترحة"}));
 expect(open).toHaveBeenCalledTimes(1);
 expect(screen.getByText("جدول الأعمال فارغ")).toBeInTheDocument();
});

it("keeps the proposal browser available at zero and the direct-topic action independent",()=>{
 const open=vi.fn();
 const direct=vi.fn();
 render(<MeetingAgendaPanel meetingId="meeting" items={[]} attachments={[]} editable busy={false} eligibleCount={0} canAddDirect onAddProposals={open} onAddDirect={direct} onMove={()=>{}} onRemove={()=>{}}/>);
 fireEvent.click(screen.getByRole("button",{name:"عرض 0 موضوعات مقترحة"}));
 fireEvent.click(screen.getByRole("button",{name:"موضوع مباشر"}));
 expect(open).toHaveBeenCalledTimes(1);
 expect(direct).toHaveBeenCalledTimes(1);
});

it("does not expose agenda actions when the meeting is not editable for the viewer",()=>{
 render(<MeetingAgendaPanel meetingId="meeting" items={[]} attachments={[]} editable={false} busy={false} eligibleCount={4} canAddDirect onAddProposals={()=>{}} onAddDirect={()=>{}} onMove={()=>{}} onRemove={()=>{}}/>);
 expect(screen.queryByRole("button",{name:"عرض 4 موضوعات مقترحة"})).not.toBeInTheDocument();
 expect(screen.queryByRole("button",{name:"موضوع مباشر"})).not.toBeInTheDocument();
});

it("opens the topic context and previous decisions inside the agenda",()=>{
 render(<MeetingAgendaPanel meetingId="meeting" items={[{
  id:"item-1",agenda_order:1,topic:{id:"topic-1",title_ar:"الخطة",context:{
   description:"تفاصيل الخطة.",route:[],previous_decisions:[{id:"decision-1",decision_no:"DEC-1",decision_text:"اعتماد مبدئي.",meeting_title_ar:"اجتماع سابق",meeting_no:"MTG-1",meeting_date:"2026-10-01",unit_name_ar:"مجلس الكلية"}],
  }},
 }]} attachments={[]} editable={false} busy={false} eligibleCount={null} onAddProposals={()=>{}} onMove={()=>{}} onRemove={()=>{}}/>);
 fireEvent.click(screen.getByRole("button",{name:"عرض تفاصيل الموضوع وقراراته السابقة"}));
 expect(screen.getByText("تفاصيل الخطة.")).toBeVisible();
 expect(screen.getByText("اعتماد مبدئي.")).toBeVisible();
 expect(screen.queryByRole("link",{name:"عرض تفاصيل الموضوع ومرفقاته"})).not.toBeInTheDocument();
});

it("lets contextual council leadership explicitly open member downloads per agenda item",async()=>{
 const user=userEvent.setup();
 const onChange=vi.fn();
 render(<MeetingAgendaPanel meetingId="meeting" items={[{
  id:"item-1",agenda_order:1,topic:{id:"topic-1",title_ar:"الخطة"},
 }]} attachments={[{
  id:"file-1",topic_id:"topic-1",agenda_item_id:"item-1",file_name:"الخطة.pdf",file_url:"/api/file",mime_type:"application/pdf",
  download_allowed:false,viewer_download_allowed:true,viewer_can_manage_downloads:true,download_revision:4,
 }]} editable busy={false} eligibleCount={0} onAddProposals={()=>{}} onMove={()=>{}} onRemove={()=>{}}
 downloadState={{pendingItemId:null,errorItemId:null,error:null,onChange}}/>);

 expect(screen.getByText("عرض فقط")).toBeInTheDocument();
 await user.click(screen.getByRole("button",{name:"فتح تنزيل المرفقات للأعضاء"}));
 expect(screen.getByRole("dialog",{name:"فتح تنزيل المرفقات للأعضاء؟"})).toBeInTheDocument();
 await user.click(screen.getByRole("button",{name:"تأكيد فتح التنزيل"}));
 expect(onChange).toHaveBeenCalledWith("item-1",true,4);
});

it("groups the agenda by domain under its opening and stops a topic from moving into another domain",()=>{
 const structure={
  domains:[{id:"d1",name_ar:"الافتتاح",sort_order:1,system_key:"opening"},{id:"d2",name_ar:"الشؤون الإدارية والمالية",sort_order:2,system_key:"administrative_financial"},{id:"d3",name_ar:"الشؤون الأكاديمية والتعليمية",sort_order:3,system_key:"academic"}],
  items:[{agenda_item_id:"a",domain_id:"d2",domain_sort:2},{agenda_item_id:"b",domain_id:"d3",domain_sort:3}],
  opening_items:[{key:"agenda_approval" as const,order:1,status:"pending" as const,title_ar:"قراءة وإقرار جدول الأعمال"}],
  can_complete_opening:false,
 };
 render(<MeetingAgendaPanel meetingId="meeting" items={[{id:"a",agenda_order:1,topic:{id:"t1",title_ar:"موازنة"}},{id:"b",agenda_order:2,topic:{id:"t2",title_ar:"خطة دراسية"}}]} structure={structure} attachments={[]} editable busy={false} eligibleCount={null} onAddProposals={()=>{}} onMove={()=>{}} onRemove={()=>{}}/>);
 expect(screen.getByRole("heading",{name:"أولاً الافتتاح"})).toBeInTheDocument();
 expect(screen.getByText(/قراءة وإقرار جدول الأعمال/)).toBeInTheDocument();
 expect(screen.getByRole("heading",{name:"ثانياً الشؤون الإدارية والمالية"})).toBeInTheDocument();
 expect(screen.getByRole("heading",{name:"ثالثاً الشؤون الأكاديمية والتعليمية"})).toBeInTheDocument();
 // Each topic is alone in its domain, so neither can move past the other.
 screen.getAllByRole("button",{name:"نقل البند إلى أعلى"}).forEach((button)=>expect(button).toBeDisabled());
 screen.getAllByRole("button",{name:"نقل البند إلى أسفل"}).forEach((button)=>expect(button).toBeDisabled());
});

it("lets the agenda manager attach a file to a direct topic, with the failure beside it",async()=>{
 const attach=vi.fn().mockRejectedValueOnce(new Error("انقطع الاتصال")).mockResolvedValueOnce(undefined);
 render(<MeetingAgendaPanel meetingId="meeting" items={[{id:"item-1",agenda_order:1,topic:{id:"topic-1",title_ar:"اعتماد خطة البحث",is_direct:true}}]} attachments={[]} editable busy={false} eligibleCount={null} onAddProposals={()=>{}} onMove={()=>{}} onRemove={()=>{}} onAttachToDirectTopic={attach}/>);
 const file=new File(["%PDF"],"محضر القسم.pdf",{type:"application/pdf"});
 await userEvent.upload(screen.getByLabelText("إرفاق ملف إلى «اعتماد خطة البحث»"),file);
 expect(attach).toHaveBeenCalledWith("topic-1",file);
 expect(await screen.findByText(/تعذر رفع «محضر القسم.pdf»: انقطع الاتصال/)).toBeInTheDocument();
 await userEvent.upload(screen.getByLabelText("إرفاق ملف إلى «اعتماد خطة البحث»"),file);
 expect(await screen.findByText("أُرفق «محضر القسم.pdf».")).toBeInTheDocument();
});

it("does not offer attaching when the agenda is not editable",()=>{
 render(<MeetingAgendaPanel meetingId="meeting" items={[{id:"item-1",agenda_order:1,topic:{id:"topic-1",title_ar:"اعتماد خطة البحث",is_direct:true}}]} attachments={[]} editable={false} busy={false} eligibleCount={null} onAddProposals={()=>{}} onMove={()=>{}} onRemove={()=>{}} onAttachToDirectTopic={vi.fn()}/>);
 expect(screen.queryByLabelText("إرفاق ملف إلى «اعتماد خطة البحث»")).not.toBeInTheDocument();
});
