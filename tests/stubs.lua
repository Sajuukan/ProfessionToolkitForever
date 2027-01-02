-- Minimal WoW API stubs for load/flow testing.
local function newFrame(name)
  local f = {shown=false, scripts={}, hooks={}, text=""}
  local mt = {__index=function(t,k) if type(k) == "string" and k:match("^%l") then return nil end return function(...) return nil end end}
  setmetatable(f, mt)
  f.Show=function(self) self.shown=true; if self.scripts.OnShow then self.scripts.OnShow(self) end; for _,h in ipairs(self.hooks.OnShow or {}) do h(self) end end
  f.Hide=function(self) local was=self.shown; self.shown=false; if was then if self.scripts.OnHide then self.scripts.OnHide(self) end; for _,h in ipairs(self.hooks.OnHide or {}) do h(self) end end end
  f.IsShown=function(self) return self.shown end
  f.SetShown=function(self,v) if v then self:Show() else self:Hide() end end
  f.SetScript=function(self,k,v) self.scripts[k]=v end
  f.HookScript=function(self,k,v) self.hooks[k]=self.hooks[k] or {}; table.insert(self.hooks[k],v) end
  f.CreateFontString=function() local fs=newFrame(); fontstrings=fontstrings or {}; table.insert(fontstrings,fs); return fs end
  f.SetText=function(self,t) self.text=t end
  f.GetText=function(self) return self.text end
  f.SetChecked=function(self,v) self.checked=v and true or false end
  f.GetChecked=function(self) return self.checked == true end
  f.IsEnabled=function(self) return self.enabled ~= false end
  f.GetStringHeight=function() return 12 end
  f.GetStringWidth=function() return 60 end
  f.CreateTexture=function() return newFrame() end
  f.CreateMaskTexture=function() return newFrame() end
  f.CreateAnimationGroup=function() local g=newFrame(); g.CreateAnimation=function() return newFrame() end; g.Play=function(self) self.playing=true end; g.Stop=function(self) self.playing=false end; return g end
  f.GetEffectiveScale=function() return 1 end
  f.GetHighlightTexture=function() return newFrame() end
  f.GetHeight=function(self) return rawget(self,"h") or 768 end
  f.SetHeight=function(self,h) self.h=h end
  f.GetScale=function(self) return rawget(self,"sc") or 1 end
  f.SetScale=function(self,v) self.sc=v end
  f.GetWidth=function(self) return rawget(self,"w") or 400 end
  f.SetWidth=function(self,w) self.w=w end
  f.GetName=function() return name or "anon" end
  f.GetPoint=function() return "CENTER",nil,"CENTER",0,0 end
  f.Enable=function(self) self.enabled=true end
  f.Disable=function(self) self.enabled=false end
  f.Click=function(self) self.scripts.OnClick(self) end
  f.GetParent=function(self) return self.parent end
  if name then _G[name]=f end
  return f
end
_G.newFrame=newFrame
registered={}
buttons={}
CreateFrame=function(kind,name,parent,template)
  local f=newFrame(name); f.parent=parent
  if template=="UIPanelButtonTemplate" or kind=="Button" then table.insert(buttons,f) end
  f.RegisterEvent=function(self,e) registered[e]=self end
  f.RegisterUnitEvent=function(self,e) registered[e]=self end
  return f
end
function FireEvent(e,...) local f=registered[e]; if f and f.scripts.OnEvent then f.scripts.OnEvent(f,e,...) end end
UIParent=newFrame(); UISpecialFrames={}
time=function() return 1000 end
date=function() return "d" end
strtrim=function(s) return (s:gsub("^%s+",""):gsub("%s+$","")) end
hooksecurefunc=function(name,fn) local orig=_G[name]; _G[name]=function(...) local r=orig(...); fn(...); return r end end
InCombatLockdown=function() return false end
C_EventUtils={IsEventValid=function() return true end}
Enum={BagIndex={CharacterBankTab_1=6,CharacterBankTab_2=7}, TooltipDataType={Item=0}, CraftingReagentType={Basic=1}}
NUM_TOTAL_EQUIPPED_BAG_SLOTS=5; ATTACHMENTS_MAX_SEND=12; ATTACHMENTS_MAX_RECEIVE=16
SlashCmdList={}; StaticPopupDialogs={}
printed={}
print=function(...) local t={} for i=1,select('#',...) do t[#t+1]=tostring(select(i,...)) end table.insert(printed,table.concat(t," ")) end
-- bags model: containers[bag][slot] = {itemID, stackCount, isLocked}
containers={}
for b=0,5 do containers[b]={} end
containers[6]={}; containers[7]={}
SLOTS={[0]=4,[1]=4,[2]=0,[3]=0,[4]=0,[5]=0,[6]=6,[7]=0}
cursor=nil
pendingBag=false
C_Container={
 GetContainerNumSlots=function(b) return SLOTS[b] or 0 end,
 GetContainerItemInfo=function(b,s) local i=containers[b] and containers[b][s]; if i then return {itemID=i.itemID,stackCount=i.stackCount,isLocked=i.isLocked} end end,
 SplitContainerItem=function(b,s,c) local i=containers[b][s]; i.stackCount=i.stackCount-c; cursor={itemID=i.itemID,count=c} if i.stackCount==0 then containers[b][s]=nil end end,
 PickupContainerItem=function(b,s)
   if cursor then
     local t=containers[b][s]
     if not t then containers[b][s]={itemID=cursor.itemID,stackCount=cursor.count}; cursor=nil; pendingBag=true
     elseif t.itemID==cursor.itemID and t.stackCount+cursor.count<=20 then t.stackCount=t.stackCount+cursor.count; cursor=nil end
   else local i=containers[b][s]; if i then cursor={itemID=i.itemID,count=i.stackCount,from={b,s}}; containers[b][s]=nil end end
 end,
}
GetCursorInfo=function() if cursor then return "item",cursor.itemID end end
ClearCursor=function() cursor=nil end
function countBags(id) local n=0 for b=0,5 do for s,i in pairs(containers[b]) do if i.itemID==id then n=n+i.stackCount end end end return n end
C_Item={GetItemCount=function(id) return countBags(id) end, GetItemNameByID=function(id) return "Item"..id end}
-- player
PLAYER={"Alt","One"}
UnitName=function() return PLAYER[1],PLAYER[2] end
-- mail
mailItems={}
GetSendMailItem=function(i) local m=mailItems[i]; if m then return "Item"..m.itemID,m.itemID,nil,m.count end end
ClickSendMailItemButton=function(i) if cursor then mailItems[i]={itemID=cursor.itemID,count=cursor.count}; cursor=nil end end
SendMail=function() end
GetInboxNumItems=function() return 0,0 end
SendMailNameEditBox=newFrame(); SendMailSubjectEditBox=newFrame()
MailFrame=newFrame("MailFrame"); SendMailFrame=newFrame("SendMailFrame")
BankFrame=newFrame("BankFrame"); MerchantFrame=newFrame("MerchantFrame")
-- merchant
GetMerchantNumItems=function() return 1 end
GetMerchantItemID=function() return 2320 end
GetMerchantItemMaxStack=function() return 20 end
C_MerchantFrame={GetItemInfo=function() return {price=10,stackCount=1,isPurchasable=true,hasExtendedCost=false} end}
GetMoney=function() return 100000 end
BuyMerchantItem=function(i,q) containers[1][4]={itemID=2320,stackCount=q or 1}; pendingBag=true end
GetCoinTextureString=function(c) return tostring(c) end
-- professions
C_TradeSkillUI={
 GetRecipeInfo=function(id) return {recipeID=id,name="Medium Armor Kit"} end,
 GetRecipeSchematic=function(id) return {reagentSlotSchematics={{reagentType=1,required=true,quantityRequired=4,reagents={{itemID=2319}}},{reagentType=1,required=true,quantityRequired=1,reagents={{itemID=2320}}}}} end,
 GetTradeSkillLineForRecipe=function() return 2945,"Leatherworking",165 end,
 SetRecipeTracked=function(id,v) tracked[id]=v end, IsRecipeTracked=function(id) return tracked[id] or false end,
 GetBaseProfessionInfo=function() return {professionID=165,professionName="Leatherworking"} end,
 OpenRecipe=function(id) opened=id end,
}
tracked={}
TooltipDataProcessor={AddTooltipPostCall=function(t,fn) tooltipFn=fn end}
GameTooltip=newFrame()

function findButton(prefix) for i=#buttons,1,-1 do local b=buttons[i]; if b.text:sub(1,#prefix)==prefix then return b end end end
function pump(n) for i=1,(n or 8) do FireEvent("BAG_UPDATE_DELAYED") end end
function dump() local t={} for b=0,7 do for s,i in pairs(containers[b]) do t[#t+1]=b.."/"..s..":"..i.itemID.."x"..i.stackCount end end table.sort(t) return table.concat(t," ") end
function mailDump() local t={} for i=1,12 do local m=mailItems[i]; if m then t[#t+1]=i..":"..m.itemID.."x"..m.count end end return table.concat(t," ") end
GetTime=function() return 5 end

C_Item.GetItemMaxStackSize=function(loc) if type(loc)~="table" then error("Usage: local stackSize = C_Item.GetItemMaxStackSize(itemLocation)") end return 20 end
ItemLocation={CreateFromBagAndSlot=function(self,b,s) return {bag=b,slot=s} end}
Minimap=newFrame("Minimap"); GetCursorPosition=function() return 0,0 end
C_TradeSkillUI.CloseTradeSkill=function() closedTS=true end

UIParent.GetRight=function() return 1920 end

C_Texture={GetAtlasInfo=function(n) return (n=="minimal-scrollbar-arrow-top" or n=="minimal-scrollbar-arrow-top-over") and {} or nil end}

-- The game's table helper.
wipe = wipe or function(t) for k in pairs(t) do t[k] = nil end return t end
C_Item.GetItemInfo = C_Item.GetItemInfo or function(id) return "Item" .. tostring(id) end
