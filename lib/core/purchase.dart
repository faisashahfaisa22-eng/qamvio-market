String afghanPhone(String input) {
  var s=input.trim().replaceAll(RegExp(r'[\s()-]'),'');
  for(var i=0;i<10;i++){
    s=s.replaceAll('۰۱۲۳۴۵۶۷۸۹'[i],'$i').replaceAll('٠١٢٣٤٥٦٧٨٩'[i],'$i');
  }
  if(s.startsWith('0093'))s='+${s.substring(2)}';
  if(s.startsWith('07'))s='+93${s.substring(1)}';
  if(s.startsWith('937'))s='+$s';
  return RegExp(r'^\+937[0-9]{8}$').hasMatch(s)?s:'';
}
int payable(int subtotal,int delivery,int pct)=>subtotal+delivery-(subtotal*pct~/100);
