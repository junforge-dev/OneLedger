namespace OneLedger.Core;

public sealed class CreditCardAccount : Extensible
{
    public int? StatementDay { get; set; }
    public int? RepaymentDay { get; set; }
    public void Validate() => Check.That((StatementDay is null or >= 1 and <= 31) && (RepaymentDay is null or >= 1 and <= 31), "出账日和还款日请填写 1 至 31 日，或留空");
}
