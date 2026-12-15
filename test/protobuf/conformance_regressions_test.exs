defmodule Protobuf.ConformanceRegressionsTest do
  use ExUnit.Case, async: true

  describe "proto3" do
    setup :url_to_message
    setup :decode_conformance_input

    @describetag message_type: "protobuf_test_messages.proto3.TestAllTypesProto3"

    # Issue #218
    @tag conformance_input: ~S(\250\037\001)
    test "Required.Proto3.ProtobufInput.UnknownVarint.ProtobufOutput",
         %{proto_input: proto_input, message_mod: message_mod} do
      assert proto_input |> message_mod.decode() |> message_mod.encode() == proto_input
    end

    @tag conformance_input: ~S|\212\023)\n#type.googleapis.com/unknown.Message\022\002\010\001|
    test "Required.Proto3.ProtobufInput.AnyUnknownTypeUrl.JsonOutput",
         %{proto_input: proto_input, message_mod: message_mod} do
      assert {:error, %Protobuf.JSON.EncodeError{} = error} =
               proto_input
               |> message_mod.decode()
               |> Protobuf.JSON.encode()

      assert Exception.message(error) =~ "unknown type_url for Google.Protobuf.Any"
    end

    @tag conformance_input: ~S(\001DEADBEEF)
    test "Required.Proto3.ProtobufInput.IllegalZeroFieldNum_Case_0",
         %{proto_input: proto_input, message_mod: message_mod} do
      assert_raise Protobuf.DecodeError, fn ->
        message_mod.decode(proto_input)
      end
    end

    @tag conformance_input: ~S{(\202\200\200\200\020}
    test "Required.Proto3.ProtobufInput.ValidDataScalar.SINT32[4].JsonOutput",
         %{proto_input: proto_input, message_mod: message_mod} do
      # Value gets "cast" back to an int32.
      assert message_mod.decode(proto_input).optional_sint32 == 1
    end

    @tag conformance_input:
           ~S{\222\001\014\022\n\010\322\t\020\322\t\370\001\322\t\222\001\014\022\n\010\341!\030\341!\370\001\341!}
    test "Required.Proto3.ProtobufInput.RepeatedScalarMessageMerge.ProtobufOutput",
         %{proto_input: proto_input, message_mod: message_mod} do
      decoded = message_mod.decode(proto_input)

      assert decoded.optional_nested_message.corecursive.repeated_int32 == [1234, 4321]
      assert decoded.optional_nested_message.corecursive.optional_int64 == 1234
    end

    @tag conformance_input: ~S(\202\007\014\022\012\010\001\020\001\310\005\001\310\005\001)
    test "Recommended.Proto3.ProtobufInput.ValidDataOneofBinary.MESSAGE.Merge.ProtobufOutput",
         %{proto_input: proto_input, message_mod: message_mod} do
      assert proto_input |> message_mod.decode() |> message_mod.encode() == proto_input
    end

    @tag conformance_input: ~S(\222\023\t\021\000\000\000\000\000\000\370\177)
    test "Recommended.Proto3.ValueRejectInfNumberValue.JsonOutput",
         %{proto_input: proto_input, message_mod: message_mod} do
      decoded = message_mod.decode(proto_input)
      assert decoded.optional_value == %Google.Protobuf.Value{kind: {:number_value, :nan}}
      assert {:error, error} = Protobuf.JSON.to_encodable(decoded)

      assert Exception.message(error) =~
               "cannot encode non-numeric float/double for Google.Protobuf.Value: :nan"
    end
  end

  test "Required.Proto2.ProtobufInput.ValidDataMap.INT32.INT32.MissingDefault.JsonOutput" do
    mod = ProtobufTestMessages.Proto2.TestAllTypesProto2
    problematic_payload = <<194, 3, 0>>
    assert %{map_int32_int32: %{0 => 0}} = mod.decode(problematic_payload)
  end

  test "Required.Proto3.JsonInput.Int32FieldQuotedExponentialValue.JsonOutput" do
    mod = ProtobufTestMessages.Proto3.TestAllTypesProto3
    problematic_payload = ~S({"optionalInt32": "1e5"})
    assert %{optional_int32: 100_000} = Protobuf.JSON.decode!(problematic_payload, mod)
  end

  test "Required.Proto2.JsonInput.AllFieldAcceptNull.ProtobufOutput" do
    mod = ProtobufTestMessages.Proto2.TestAllTypesProto2
    problematic_payload = ~S({
      "map_bool_bool": null,
      "repeated_int32": null
    })

    assert %{
             map_bool_bool: map_bool_bool,
             repeated_int32: []
           } = Protobuf.JSON.decode!(problematic_payload, mod)

    assert is_map(map_bool_bool) and map_size(map_bool_bool) == 0
  end

  describe "proto2" do
    setup :url_to_message
    setup :decode_conformance_input

    @describetag message_type: "protobuf_test_messages.proto2.TestAllTypesProto2"
    @tag conformance_input:
           ~S{\332\002(\000\001\377\377\377\377\377\377\377\377\377\001\316\302\361\005\200\200\200\200 \377\377\377\377\377\377\377\377\177\200\200\200\200\200\200\200\200\200\001}
    test "Recommended.Proto2.ProtobufInput.ValidDataRepeated.BOOL.PackedInput.DefaultOutput.ProtobufOutput",
         %{proto_input: proto_input, message_mod: message_mod} do
      assert message_mod.decode(proto_input).repeated_bool == [
               false,
               true,
               true,
               true,
               true,
               true,
               true
             ]
    end
  end

  # Upstream conformance "BadTag" tests. A field tag is a varint encoding
  # (field_number << 3) | wire_type. Since the field number is at most 2^29 - 1, a valid tag fits
  # in an unsigned 32-bit integer (at most 5 varint bytes, the 5th carrying only 4 bits). The
  # byte sequences below all encode field 1 with an invalid tag and must be rejected. They are
  # built exactly like protobuf's binary_json_conformance_suite.cc: a continuation-bit-tagged
  # field-1 varint tag (0x88) followed by the malformed continuation and a varint(1234) payload.
  describe "bad tags" do
    # 0x88 + "\x80\x80\x80\x80\x80\x0F" + varint(1234): tag value exceeds 2^32 - 1.
    @field_number_too_high <<0x88, 0x80, 0x80, 0x80, 0x80, 0x80, 0x0F, 0xD2, 0x09>>

    # 0x88 + "\x80\x80\x80\x40" + varint(1234): tag value exceeds 2^32 - 1 (just barely).
    @field_number_slightly_too_high <<0x88, 0x80, 0x80, 0x80, 0x40, 0xD2, 0x09>>

    # 0x88 + "\x80\x80\x80\x80\x80\x80\x80\x00" + varint(1234): tag varint is overlong (> 5 bytes).
    @overlong_varint <<0x88, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x00, 0xD2, 0x09>>

    for mod <- [
          ProtobufTestMessages.Proto2.TestAllTypesProto2,
          ProtobufTestMessages.Proto3.TestAllTypesProto3
        ] do
      test "BadTag_FieldNumberTooHigh (#{inspect(mod)})" do
        assert_raise Protobuf.DecodeError, fn -> unquote(mod).decode(@field_number_too_high) end
      end

      test "BadTag_FieldNumberSlightlyTooHigh (#{inspect(mod)})" do
        assert_raise Protobuf.DecodeError, fn ->
          unquote(mod).decode(@field_number_slightly_too_high)
        end
      end

      test "BadTag_OverlongVarint (#{inspect(mod)})" do
        assert_raise Protobuf.DecodeError, fn -> unquote(mod).decode(@overlong_varint) end
      end
    end
  end

  describe "JSON" do
    setup :url_to_message

    @describetag message_type: "protobuf_test_messages.proto3.TestAllTypesProto3"

    test "Recommended.Proto3.JsonInput.NullValueInOtherOneofNewFormat.Validator",
         %{message_mod: message_mod} do
      json = "{\"oneofNullValue\": null}"

      assert json
             |> Protobuf.JSON.decode!(message_mod)
             |> Protobuf.JSON.encode!()
             |> Jason.decode!() == Jason.decode!(json)
    end

    test "Recommended.Proto3.JsonInput.NullValueInOtherOneofOldFormat.Validator",
         %{message_mod: message_mod} do
      json = "{\"oneofNullValue\": \"NULL_VALUE\"}"

      assert json
             |> Protobuf.JSON.decode!(message_mod)
             |> Protobuf.JSON.encode!()
             |> Jason.decode!() == %{"oneofNullValue" => nil}
    end
  end

  test "memory leak and infinite loop regression" do
    mod = ProtobufTestMessages.Proto2.TestAllTypesProto2

    problematic_payload =
      <<224, 4, 0, 224, 4, 185, 96, 224, 4, 255, 255, 255, 255, 255, 255, 255, 255, 127, 224, 4,
        128, 128, 128, 128, 128, 128, 128, 128, 128, 1>>

    assert %^mod{} = mod.decode(problematic_payload)
  end

  defp url_to_message(%{message_type: type_url}) do
    case type_url do
      "protobuf_test_messages.proto3.TestAllTypesProto3" ->
        %{message_mod: ProtobufTestMessages.Proto3.TestAllTypesProto3}

      "protobuf_test_messages.proto2.TestAllTypesProto2" ->
        %{message_mod: ProtobufTestMessages.Proto2.TestAllTypesProto2}
    end
  end

  defp decode_conformance_input(%{conformance_input: conformance_input}) do
    %{proto_input: conformance_input_to_binary(conformance_input)}
  end

  defp decode_conformance_input(context) do
    context
  end

  defp conformance_input_to_binary(<<?\\, d1, d2, d3, rest::binary>>)
       when d1 in ?0..?9 and d2 in ?0..?9 and d3 in ?0..?9 do
    integer = Integer.undigits([d1 - ?0, d2 - ?0, d3 - ?0], 8)
    <<integer, conformance_input_to_binary(rest)::binary>>
  end

  defp conformance_input_to_binary(<<?\\, char, rest::binary>>) when char in [?n, ?t, ?r, ?\\] do
    <<escape_char(char), conformance_input_to_binary(rest)::binary>>
  end

  defp conformance_input_to_binary(<<byte, rest::binary>>) do
    <<byte, conformance_input_to_binary(rest)::binary>>
  end

  defp conformance_input_to_binary(<<>>) do
    <<>>
  end

  defp escape_char(?n), do: ?\n
  defp escape_char(?t), do: ?\t
  defp escape_char(?r), do: ?\r
  defp escape_char(?\\), do: ?\\
end
