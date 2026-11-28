# Шаблоны кода ServiceTemplate (template-scaffolder)

Внимание: каталог `refs/` НЕ сканируется Kilo как агенты — файл здесь не является агентом.
Конвенция: ленивые справочники всех агентов хранятся в `refs/<agent>/`.

Компилируемые образцы для `canon/template-scaffolder.md`: фича (вертикальный срез) и агрегат.
Образец обязан компилироваться — при правках шаблона сверяйте имена членов.

## Фича: Feature/Invoice/Create/

### Create.cs — Endpoint + Handle

```csharp
// Feature/Invoice/Create/Create.cs
internal sealed record CreateResponse(Guid InvoiceId);

public class CreateInvoice
{
    // Handle — статический метод с DI через параметры
    private static async Task<Results<Ok<CreateResponse>, ValidationProblem>> Handle(
        [FromBody] CreateInvoiceRequest createRequest,
        IInvoiceRepository invoiceRepository,
        CancellationToken cancellationToken)
    {
        var invoice = createRequest.ToInvoice();
        await invoiceRepository.AddAsync(invoice, cancellationToken);
        await invoiceRepository.CommitAsync(cancellationToken);
        return TypedResults.Ok(new CreateResponse(invoice.Id));
    }

    public class Endpoint : EndpointBase
    {
        protected override string Name => nameof(CreateInvoice);

        protected override RouteHandlerBuilder MapEndpointCore(IEndpointRouteBuilder app)
            => app.MapPost("invoices", Handle)
                .AddEndpointFilter<ValidationFilter<CreateInvoiceRequest>>()
                .Produces<CreateResponse>()
                .ProducesProblem(StatusCodes.Status500InternalServerError)
                .ProducesValidationProblem()
                .WithTags("Invoices");
    }
}
```

### Request DTO

```csharp
internal sealed record CreateInvoiceRequest(
    Guid OwnerUuid,
    string Name,
    decimal FullAmount,
    string Currency,
    IReadOnlyList<ItemDto> Items);
```

### Mapping

```csharp
internal static class CreateMappingExtensions
{
    public static Invoice ToInvoice(this CreateInvoiceRequest request)
    {
        var invoice = Invoice.Create(request.OwnerUuid, request.Name, request.FullAmount);
        foreach (var item in request.Items)
        {
            invoice.AddItem(item.Name, new Quantity(item.Quantity.Value, item.Quantity.Measure), item.ItemAmount);
        }
        return invoice;
    }
}
```

### Validators

```csharp
internal sealed partial class CreateInvoiceRequestValidator : AbstractValidator<CreateInvoiceRequest>
{
    public CreateInvoiceRequestValidator()
    {
        RuleFor(r => r.OwnerUuid).NotEmpty().WithMessage("Owner UUID обязателен");
        RuleFor(r => r.Name).NotEmpty().MaximumLength(255).WithMessage("Название обязательно");
        RuleFor(r => r.Currency).Must(v => IsoCurrencyCode().IsMatch(v)).WithMessage("Неверный код валюты");
        RuleFor(r => r.Items).NotEmpty().ForEach(item => item.SetValidator(new ItemDtoValidator()));
    }

    [GeneratedRegex("^[A-Z]{3}$")]
    private static partial Regex IsoCurrencyCode();
}
```

> GeneratedRegex уже генерирует оптимизированную реализацию — `RegexOptions.Compiled` не добавляется.

## Агрегат: Core/NewAggregate/

### Класс агрегата

```csharp
public class Order : EntityWithDomainEvents, IAggregateRoot
{
    internal readonly List<OrderItem> _items = [];
    internal Order() { }
    public string Name { get; internal set; }
    public IReadOnlyCollection<OrderItem> Items => _items.AsReadOnly();
    internal void RaiseDomainEvent(IDomainEvent domainEvent) => AddDomainEvent(domainEvent);
}
```

### Extension-поведение

```csharp
public static class OrderExtensions
{
    extension(Order)
    {
        public static Order Create(string name)
        {
            Guard.IsNotNull(name);
            var order = new Order { Name = name };
            order.RaiseDomainEvent(new OrderCreatedEvent(order.Id, name));
            return order;
        }
    }
    extension(Order order)
    {
        public void AddItem(...)
        {
            // инварианты + mutation
        }
    }
}
```
