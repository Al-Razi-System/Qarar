import {fireEvent,render,screen} from "@testing-library/react";
import {expect,it,vi} from "vitest";
import {RejectedVoteResolutionDialog,type PendingRejectedVoteResolution} from "./rejected-vote-resolution-dialog";

const base:PendingRejectedVoteResolution={voting_round_id:"round",topic_title:"خطة البرنامج",destination_unit_name_ar:"مجلس الكلية",origin_unit_name_ar:"مجلس القسم",has_lower_councils:true,suggested_resolution:"final_reject",expected_version:0};

it("offers the chair the two choices and requires a reason to return the topic down to the first council",()=>{
 const onSubmit=vi.fn();
 render(<RejectedVoteResolutionDialog item={base} pending={false} error={null} onSubmit={onSubmit}/>);
 expect(screen.getByRole("dialog",{name:"حسم نتيجة عدم الموافقة"})).toBeInTheDocument();
 expect(screen.getByRole("button",{name:/إنهاء الموضوع بالرفض/})).toHaveAttribute("aria-pressed","true");
 fireEvent.click(screen.getByRole("button",{name:/إعادته للمجلس الأدنى حتى مجلس القسم/}));
 expect(screen.getByText(/تُضاف ملحوظة الإعادة إلى محاضرها/)).toBeInTheDocument();
 fireEvent.change(screen.getByLabelText("سبب إعادة الموضوع"),{target:{value:"قصير"}});
 expect(screen.getByRole("button",{name:"تأكيد قرار الرئيس"})).toBeDisabled();
 fireEvent.change(screen.getByLabelText("سبب إعادة الموضوع"),{target:{value:"مخالف لشروط اعتماد البرامج"}});
 fireEvent.click(screen.getByRole("button",{name:"تأكيد قرار الرئيس"}));
 expect(onSubmit).toHaveBeenCalledWith("return_to_origin","مخالف لشروط اعتماد البرامج");
});

it("at the first council the return goes to the topic's submitter, and the route's suggestion is preselected",()=>{
 const onSubmit=vi.fn();
 render(<RejectedVoteResolutionDialog item={{...base,has_lower_councils:false,suggested_resolution:"return_to_origin"}} pending={false} error={null} onSubmit={onSubmit}/>);
 expect(screen.getByRole("button",{name:/إعادته لمقدّم الموضوع/})).toHaveAttribute("aria-pressed","true");
 expect(screen.queryByText(/المجلس الأدنى/)).not.toBeInTheDocument();
});

it("ends the topic without a reason",()=>{
 const onSubmit=vi.fn();
 render(<RejectedVoteResolutionDialog item={base} pending={false} error={null} onSubmit={onSubmit}/>);
 fireEvent.click(screen.getByRole("button",{name:"تأكيد قرار الرئيس"}));
 expect(onSubmit).toHaveBeenCalledWith("final_reject","");
});
